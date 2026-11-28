# frozen_string_literal: true

# Petso additions to the DocuSeal open-source edition. See PETSO.md.
namespace :api, defaults: { format: :json } do
  post 'templates/pdf', to: 'petso_templates_pdf#create', as: :petso_templates_pdf
end
