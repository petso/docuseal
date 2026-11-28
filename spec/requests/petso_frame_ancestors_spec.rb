# frozen_string_literal: true

# Petso addition: signing pages can be framed by the origins in PETSO_FRAME_ANCESTORS (see PETSO.md).
describe 'Petso signing form framing' do
  let(:account) { create(:account) }
  let(:author) { create(:user, account:) }
  let(:template) { create(:template, account:, author:, only_field_types: %w[text]) }
  let(:submitter) { create(:submission, :with_submitters, template:).submitters.first }

  around do |example|
    previous = ENV.fetch('PETSO_FRAME_ANCESTORS', nil)
    example.run
  ensure
    ENV['PETSO_FRAME_ANCESTORS'] = previous
  end

  def frame_ancestors
    response.headers['content-security-policy'].to_s.split(';').map(&:strip).find do |directive|
      directive.start_with?('frame-ancestors')
    end
  end

  it 'keeps the default protection when no origin is configured' do
    ENV['PETSO_FRAME_ANCESTORS'] = nil

    get submit_form_path(slug: submitter.slug)

    expect(response).to have_http_status(:ok)
    expect(response.headers['x-frame-options']).to eq('SAMEORIGIN')
    expect(frame_ancestors).to be_nil
  end

  it 'lets the configured origins frame the signing form' do
    ENV['PETSO_FRAME_ANCESTORS'] = 'https://adoptant.petso.fr, http://localhost:3011'

    get submit_form_path(slug: submitter.slug)

    expect(response).to have_http_status(:ok)
    expect(response.headers['x-frame-options']).to be_nil
    expect(frame_ancestors).to eq("frame-ancestors 'self' https://adoptant.petso.fr http://localhost:3011")
    expect(response.headers['content-security-policy']).to include("script-src 'self'")
  end

  it 'ignores values that are not plain origins' do
    ENV['PETSO_FRAME_ANCESTORS'] = 'https://adoptant.petso.fr; script-src * http://evil.example'

    get submit_form_path(slug: submitter.slug)

    expect(frame_ancestors).to eq("frame-ancestors 'self' https://adoptant.petso.fr")
  end

  it 'keeps the default protection on every other page' do
    ENV['PETSO_FRAME_ANCESTORS'] = 'https://adoptant.petso.fr'

    get '/sign_in'

    expect(response.headers['x-frame-options']).to eq('SAMEORIGIN')
    expect(frame_ancestors).to be_nil
  end
end
