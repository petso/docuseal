# frozen_string_literal: true

# Petso addition: PETSO_SIGNING_FORM_CSS is inlined into the signing pages only (see PETSO.md).
describe 'Petso signing form stylesheet' do
  let(:account) { create(:account) }
  let(:author) { create(:user, account:) }
  let(:template) { create(:template, account:, author:, only_field_types: %w[text]) }
  let(:submitter) { create(:submission, :with_submitters, template:).submitters.first }
  let(:css_file) do
    Tempfile.new(['petso', '.css']).tap do |file|
      file.write('.base-button { background-color: #F3B700; } </style><script>alert(1)</script>')
      file.flush
    end
  end

  around do |example|
    previous = ENV.fetch('PETSO_SIGNING_FORM_CSS', nil)
    example.run
  ensure
    ENV['PETSO_SIGNING_FORM_CSS'] = previous
  end

  def style_tag
    Nokogiri::HTML(response.body).at_css('style#petso-signing-form-style')
  end

  it 'leaves the signing form unchanged when no stylesheet is configured' do
    ENV['PETSO_SIGNING_FORM_CSS'] = nil

    get submit_form_path(slug: submitter.slug)

    expect(response).to have_http_status(:ok)
    expect(style_tag).to be_nil
  end

  it 'inlines the stylesheet at the end of the head of the signing form' do
    ENV['PETSO_SIGNING_FORM_CSS'] = css_file.path

    get submit_form_path(slug: submitter.slug)

    expect(response).to have_http_status(:ok)
    expect(style_tag.parent.name).to eq('head')
    expect(style_tag.text).to include('.base-button { background-color: #F3B700; }')
    # A </style> in the file can't close the element: the rest stays inert text inside it.
    expect(Nokogiri::HTML(response.body).css('script').map(&:text)).not_to include(a_string_including('alert(1)'))
    expect(style_tag.text).to include('<\/style><script>alert(1)</script>')
  end

  it 'does not touch other pages' do
    ENV['PETSO_SIGNING_FORM_CSS'] = css_file.path

    get '/sign_in'

    expect(style_tag).to be_nil
  end

  it 'ignores a path that does not exist' do
    ENV['PETSO_SIGNING_FORM_CSS'] = '/nonexistent/petso.css'

    get submit_form_path(slug: submitter.slug)

    expect(response).to have_http_status(:ok)
    expect(style_tag).to be_nil
  end
end
