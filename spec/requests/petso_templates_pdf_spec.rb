# frozen_string_literal: true

# Petso addition: POST /api/templates/pdf (see PETSO.md).
describe 'Petso templates from PDF API' do
  let(:account) { create(:account) }
  let(:author) { create(:user, account:) }
  let(:headers) { { 'x-auth-token': author.access_token.token } }
  let(:pdf_data) { Rails.root.join('spec/fixtures/sample-document.pdf').binread }
  let(:pdf_base64) { Base64.strict_encode64(pdf_data) }
  let(:allowed_host) { 'petso-adoption-attempts-documents.s3.amazonaws.com' }

  let(:fields) do
    [
      { name: 'Mention à recopier', type: 'text', areas: [{ page: 1, x: 0.1, y: 0.1, w: 0.8, h: 0.2 }] },
      { type: 'signature', areas: [{ page: 1, x: 0.25, y: 0.7, w: 0.5, h: 0.15 }] }
    ]
  end

  around do |example|
    previous = ENV.fetch('PETSO_TEMPLATE_PDF_ALLOWED_HOSTS', nil)
    ENV['PETSO_TEMPLATE_PDF_ALLOWED_HOSTS'] = allowed_host
    example.run
  ensure
    ENV['PETSO_TEMPLATE_PDF_ALLOWED_HOSTS'] = previous
  end

  def create_template(body)
    post '/api/templates/pdf', params: body.to_json, headers: headers.merge('content-type': 'application/json')
  end

  it 'creates a template from a base64 PDF with fields placed by 1-based page coordinates' do
    external_id = { source: 'petso', attemptId: 'attempt-1', generation: 'abc' }.to_json

    create_template(external_id:, documents: [{ name: 'B-1-certificate.pdf', file: pdf_base64, fields: }])

    expect(response).to have_http_status(:ok)

    template = Template.find(response.parsed_body['id'])
    attachment_uuid = template.schema.first['attachment_uuid']

    expect(response.parsed_body).to include('slug' => template.slug, 'external_id' => external_id)
    expect(template.account).to eq(account)
    expect(template.schema.size).to eq(1)
    expect(template.documents.map(&:uuid)).to eq([attachment_uuid])
    expect(template.fields.pluck('type')).to eq(%w[text signature])
    expect(template.fields.first['name']).to eq('Mention à recopier')
    expect(template.fields.pluck('submitter_uuid').uniq).to eq([template.submitters.first['uuid']])
    expect(template.fields.first['areas']).to eq(
      [{ 'x' => 0.1, 'y' => 0.1, 'w' => 0.8, 'h' => 0.2, 'attachment_uuid' => attachment_uuid, 'page' => 0 }]
    )
  end

  it 'creates a usable template: a personal submission can be created from it' do
    create_template(documents: [{ file: pdf_base64, fields: }])
    template_id = response.parsed_body['id']

    post '/api/submissions',
         params: { template_id:, send_email: false,
                   submitters: [{ role: Template.find(template_id).submitters.first['name'],
                                  email: 'adopter@example.com' }] }.to_json,
         headers: headers.merge('content-type': 'application/json')

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.first).to include('email' => 'adopter@example.com', 'slug' => be_present)
  end

  it 'renders only the first page image up front and the other pages on demand' do
    three_pages = HexaPDF::Document.new.tap { |doc| 3.times { doc.pages.add } }
    data = StringIO.new.tap { |io| three_pages.write(io) }.string

    create_template(documents: [{ file: Base64.strict_encode64(data),
                                  fields: [{ type: 'signature',
                                             areas: [{ page: 3, x: 0.1, y: 0.1, w: 0.2, h: 0.1 }] }] }])

    expect(response).to have_http_status(:ok)

    attachment = Template.find(response.parsed_body['id']).documents.first

    expect(attachment.metadata.dig('pdf', 'number_of_pages')).to eq(3)
    expect(attachment.preview_images.map { |image| image.blob.filename.to_s }).to eq(['0.png'])
    expect(Thread.current[Petso::LazyPagePreviews::THREAD_KEY]).to be_nil

    get "/preview/#{attachment.signed_key}/2.jpg"

    expect(response).to have_http_status(:redirect)
    expect(attachment.reload.preview_images.count).to eq(2)
  end

  it 'queues the rendering of the other pages in the background' do
    three_pages = HexaPDF::Document.new.tap { |doc| 3.times { doc.pages.add } }
    data = StringIO.new.tap { |io| three_pages.write(io) }.string

    create_template(documents: [{ file: Base64.strict_encode64(data),
                                  fields: [{ type: 'signature',
                                             areas: [{ page: 1, x: 0.1, y: 0.1, w: 0.2, h: 0.1 }] }] }])

    attachment = Template.find(response.parsed_body['id']).documents.first

    expect(Petso::RenderPagePreviewsJob.jobs.pluck('args')).to eq([[attachment.id]])

    Petso::RenderPagePreviewsJob.drain

    expect(attachment.reload.preview_images.map { |image| image.blob.filename.to_s }).to contain_exactly(
      '0.png', '1.jpg', '2.jpg'
    )

    # A page rendered on demand meanwhile is not rendered twice.
    Petso::RenderPagePreviewsJob.new.perform(attachment.id)

    expect(attachment.reload.preview_images.count).to eq(3)
  end

  it 'downloads a PDF from an allowed host' do
    url = "https://#{allowed_host}/B-1-certificate.pdf"
    stub_request(:get, url).to_return(status: 200, body: pdf_data, headers: { 'Content-Type' => 'application/pdf' })

    create_template(documents: [{ name: 'B-1-certificate.pdf', file: url, fields: }])

    expect(response).to have_http_status(:ok)
    expect(Template.find(response.parsed_body['id']).documents.size).to eq(1)
  end

  it 'refuses to download from any other host' do
    create_template(documents: [{ file: 'https://example.com/internal.pdf', fields: }])

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['error']).to include('downloads are only allowed')
    expect(a_request(:get, 'https://example.com/internal.pdf')).not_to have_been_made
  end

  it 'refuses plain http even from an allowed host' do
    create_template(documents: [{ file: "http://#{allowed_host}/B-1-certificate.pdf", fields: }])

    expect(response).to have_http_status(:unprocessable_content)
  end

  it 'refuses a page beyond the end of the document' do
    create_template(documents: [{ file: pdf_base64,
                                  fields: [{ type: 'signature',
                                             areas: [{ page: 999, x: 0.1, y: 0.1, w: 0.1, h: 0.1 }] }] }])

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['error']).to include('beyond the last page')
    expect(Template.count).to eq(0)
  end

  it 'requires documents' do
    create_template(name: 'Empty')

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['error']).to eq('documents is required')
  end

  it 'requires an API key' do
    post '/api/templates/pdf', params: { documents: [{ file: pdf_base64 }] }.to_json,
                               headers: { 'content-type': 'application/json' }

    expect(response).to have_http_status(:unauthorized)
  end
end
