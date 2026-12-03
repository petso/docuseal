# frozen_string_literal: true

# Petso addition: the attribution line under the document on the signing page (see PETSO.md).
describe 'Petso signing page attribution' do
  let(:account) { create(:account) }
  let(:author) { create(:user, account:) }
  let(:template) { create(:template, account:, author:, only_field_types: %w[text]) }
  let(:submitter) { create(:submission, :with_submitters, template:).submitters.first }

  def attribution
    Nokogiri::HTML(response.body).css('div.text-center.px-2').find { |div| div.at_css('a[href*="docuseal"]') }
  end

  it 'says the electronic signature is managed by DocuSeal and links to DocuSeal' do
    get submit_form_path(slug: submitter.slug, lang: 'fr')

    expect(response).to have_http_status(:ok)
    expect(attribution.text.squish).to eq('Signature électronique gérée par DocuSeal')
    expect(attribution.at_css('a')['href']).to eq("#{Docuseal::PRODUCT_URL}/start")
  end

  it 'falls back to English in other languages' do
    get submit_form_path(slug: submitter.slug, lang: 'de')

    expect(attribution.text.squish).to eq('Electronic signature managed by DocuSeal')
  end

  it 'keeps the DocuSeal logo above the document' do
    get submit_form_path(slug: submitter.slug, lang: 'fr')

    expect(Nokogiri::HTML(response.body).at_css('#scrollbox div.flex.mt-4 a svg')).to be_present
  end
end
