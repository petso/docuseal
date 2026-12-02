# frozen_string_literal: true

module Petso
  # Renders the page images that POST /api/templates/pdf left out (see LazyPagePreviews), one page at a time, right
  # after the template is created.
  #
  # Petso now creates the form when the association sends the document, usually long before the adopter opens it.
  # Rendering the pages here means the signing form finds them ready. Left to the form, the browser asks for every
  # missing page at once: on our 4-CPU server each one then took 8-16 s and held a web thread, and the adopter's
  # first "Suivant" waited 17 s behind them.
  class RenderPagePreviewsJob
    include Sidekiq::Job

    MAX_PAGES = 50

    def perform(attachment_id)
      attachment = ActiveStorage::Attachment.find_by(id: attachment_id)
      return unless attachment&.content_type == Templates::ProcessDocument::PDF_CONTENT_TYPE

      number_of_pages = attachment.metadata.dig('pdf', 'number_of_pages').to_i
      return if number_of_pages <= 1

      attachment.blob.open do |file|
        (0...[number_of_pages, MAX_PAGES].min).each do |page_number|
          # The signing form may have rendered this page on demand meanwhile.
          next if rendered_pages(attachment).include?(page_number)

          File.open(file.path, 'rb') do |io|
            Templates::ProcessDocument.generate_pdf_preview_from_io(attachment, io, page_number)
          end
        end
      end
    end

    private

    def rendered_pages(attachment)
      attachment.preview_images.joins(:blob).pluck('active_storage_blobs.filename').map(&:to_i)
    end
  end
end
