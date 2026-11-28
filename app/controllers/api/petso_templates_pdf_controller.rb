# frozen_string_literal: true

module Api
  # POST /api/templates/pdf: creates a template from PDF documents with fields placed by coordinates.
  # Petso addition to the open-source edition, see PETSO.md and Petso::CreateTemplateFromPdf.
  class PetsoTemplatesPdfController < ApiBaseController
    def create
      authorize!(:create, Template)

      template = Petso::CreateTemplateFromPdf.call(current_user, template_params)

      render json: Templates::SerializeForApi.call(template)
    rescue Petso::CreateTemplateFromPdf::Error, Templates::CreateAttachments::InvalidFileType => e
      render json: { error: e.message }, status: :unprocessable_content
    rescue Templates::CreateAttachments::PdfEncrypted
      render json: { error: 'The PDF is password protected' }, status: :unprocessable_content
    end

    private

    def template_params
      params.permit(
        :name, :external_id, :folder_name, :shared_link,
        documents: [
          :name, :file,
          { fields: [:name, :type, :role, :required, { areas: %i[page x y w h] }] }
        ]
      ).to_h.with_indifferent_access
    end
  end
end
