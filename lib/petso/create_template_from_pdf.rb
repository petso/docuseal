# frozen_string_literal: true

module Petso
  # Creates a template from PDF documents and fields placed by coordinates, with the same input as the
  # DocuSeal cloud `POST /templates/pdf` endpoint, so the Petso backend can talk to this instance unchanged.
  #
  # It only reuses what the open-source edition already does when a PDF is uploaded in the admin screen
  # (Templates::CreateAttachments), then stores the fields the way the template editor does.
  module CreateTemplateFromPdf
    Error = Class.new(StandardError)

    MAX_FILE_SIZE = 20.megabytes
    FIELD_TYPES = %w[text signature initials date number image checkbox multiple file radio select cells stamp
                     payment phone verification kba strikethrough heading datenow].freeze

    module_function

    # params: { name:, external_id:, folder_name:, shared_link:,
    #           documents: [{ name:, file: <https URL or base64>, fields: [{ name:, type:, role:, required:,
    #                         areas: [{ page: <1-based>, x:, y:, w:, h: }] }] }] }
    def call(user, params)
      documents_params = Array.wrap(params[:documents])
      raise Error, 'documents is required' if documents_params.empty?

      files = documents_params.map.with_index { |document, index| build_file(document, index) }
      template = build_template(user, params, files)

      ApplicationRecord.transaction do
        template.save!
        # Only the first page image is rendered now; RenderPagePreviewsJob renders the others in the background, and
        # the signing form renders on demand any page still missing when it opens.
        Petso::LazyPagePreviews.with_max_pages(0) { attach_documents(template, files, documents_params) }
      end

      template.documents.each { |attachment| Petso::RenderPagePreviewsJob.perform_async(attachment.id) }

      WebhookUrls.enqueue_events(template, 'template.created')
      SearchEntries.enqueue_reindex(template)

      template
    ensure
      files&.each { |file| file.tempfile.close! }
    end

    def build_template(user, params, files)
      template = Template.new(
        account: user.account,
        author: user,
        folder: TemplateFolders.find_or_create_by_name(user, params[:folder_name]),
        name: params[:name].presence || File.basename(files.first.original_filename, '.*'),
        external_id: params[:external_id].presence,
        shared_link: ActiveModel::Type::Boolean.new.cast(params[:shared_link]) || false
      )

      Templates.maybe_assign_access(template)

      template
    end

    def attach_documents(template, files, documents_params)
      attachments = files.flat_map do |file|
        documents, = Templates::CreateAttachments.call(template, { files: [file] })
        documents
      end

      template.schema = attachments.map do |attachment|
        { attachment_uuid: attachment.uuid, name: File.basename(attachment.blob.filename.to_s, '.*') }
      end

      submitters = template.submitters.map(&:dup)
      template.fields = build_fields(submitters, documents_params, attachments)
      template.submitters = submitters
      template.save!
    end

    def build_file(document, index)
      source = document[:file].to_s
      raise Error, "documents[#{index}].file is required" if source.blank?

      data = source.match?(%r{\Ahttps?://}i) ? download(source, index) : decode_base64(source, index)
      if data.bytesize > MAX_FILE_SIZE
        raise Error,
              "documents[#{index}].file is larger than #{MAX_FILE_SIZE / 1.megabyte} MB"
      end

      tempfile = Tempfile.new(['petso-template', '.pdf'])
      tempfile.binmode
      tempfile.write(data)
      tempfile.rewind

      filename = document[:name].presence || "document-#{index + 1}.pdf"
      filename = "#{filename}.pdf" unless filename.downcase.end_with?('.pdf')

      ActionDispatch::Http::UploadedFile.new(tempfile:, filename: filename.tr('/', '-'),
                                             type: Marcel::MimeType.for(tempfile))
    end

    # The server downloads whatever URL it is given, so only the hosts listed in
    # PETSO_TEMPLATE_PDF_ALLOWED_HOSTS are accepted (no URL download at all when it is not set).
    def download(url, index)
      uri = Addressable::URI.parse(url)
      allowed_hosts = ENV.fetch('PETSO_TEMPLATE_PDF_ALLOWED_HOSTS', '').split(',').map(&:strip).compact_blank

      unless uri.normalized_scheme == 'https' && allowed_hosts.include?(uri.normalized_host)
        raise Error, "documents[#{index}].file: downloads are only allowed over https from #{allowed_hosts.join(', ')}"
      end

      DownloadUtils.call(url, validate: true).body
    rescue DownloadUtils::UnableToDownload => e
      raise Error, "documents[#{index}].file could not be downloaded: #{e.message}"
    end

    def decode_base64(source, index)
      Base64.strict_decode64(source.sub(/\Adata:[^;]*;base64,/, ''))
    rescue ArgumentError
      raise Error, "documents[#{index}].file must be an https URL or base64 data"
    end

    def build_fields(submitters, documents_params, attachments)
      documents_params.each_with_index.flat_map do |document, document_index|
        attachment = attachments[document_index]
        number_of_pages = attachment.metadata.dig('pdf', 'number_of_pages')

        Array.wrap(document[:fields]).map.with_index do |field, field_index|
          type = field[:type].presence || 'text'
          unless FIELD_TYPES.include?(type)
            raise Error, "documents[#{document_index}].fields[#{field_index}].type '#{type}' is not supported"
          end

          submitter = submitter_for(submitters, field[:role])

          {
            'uuid' => SecureRandom.uuid,
            'submitter_uuid' => submitter['uuid'],
            'name' => field[:name].to_s,
            'type' => type,
            'required' => field.key?(:required) ? ActiveModel::Type::Boolean.new.cast(field[:required]) : true,
            'preferences' => {},
            'areas' => Array.wrap(field[:areas]).map.with_index do |area, area_index|
              build_area(area, attachment, number_of_pages, "documents[#{document_index}].fields[#{field_index}]" \
                                                            ".areas[#{area_index}]")
            end
          }
        end
      end
    end

    def submitter_for(submitters, role)
      return submitters.first if role.blank?

      submitters.find { |submitter| submitter['name'] == role } ||
        { 'name' => role, 'uuid' => SecureRandom.uuid }.tap { |submitter| submitters << submitter }
    end

    # Areas use 1-based pages like the cloud API; templates store them 0-based.
    def build_area(area, attachment, number_of_pages, path)
      page = Integer(area[:page] || 1, exception: false)
      raise Error, "#{path}.page must be a page number starting at 1" if page.nil? || page < 1
      if number_of_pages && page > number_of_pages
        raise Error,
              "#{path}.page #{page} is beyond the last page (#{number_of_pages})"
      end

      coordinates = %i[x y w h].to_h do |key|
        value = Float(area[key], exception: false)
        raise Error, "#{path}.#{key} must be a number between 0 and 1" if value.nil? || value.negative? || value > 1

        [key.to_s, value]
      end

      coordinates.merge('attachment_uuid' => attachment.uuid, 'page' => page - 1)
    end
  end
end
