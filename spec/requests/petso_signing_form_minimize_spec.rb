# frozen_string_literal: true

# Petso addition: with PETSO_SIGNING_FORM_MINIMIZE_ON_DESKTOP=true the signing form starts folded on a computer
# (see PETSO.md).
describe 'Petso signing form folded on a computer' do
  let(:account) { create(:account) }
  let(:author) { create(:user, account:) }
  let(:template) { create(:template, account:, author:, only_field_types: %w[text]) }
  let(:submitter) { create(:submission, :with_submitters, template:).submitters.first }

  around do |example|
    previous = ENV.fetch('PETSO_SIGNING_FORM_MINIMIZE_ON_DESKTOP', nil)
    example.run
  ensure
    ENV['PETSO_SIGNING_FORM_MINIMIZE_ON_DESKTOP'] = previous
  end

  def submission_form
    Nokogiri::HTML(response.body).at_css('submission-form')
  end

  it 'leaves the signing form unchanged when the option is off' do
    ENV['PETSO_SIGNING_FORM_MINIMIZE_ON_DESKTOP'] = nil

    get submit_form_path(slug: submitter.slug)

    expect(response).to have_http_status(:ok)
    expect(submission_form['data-minimize-on-desktop']).to be_nil
  end

  it 'asks the signing form to start folded on a computer when the option is on' do
    ENV['PETSO_SIGNING_FORM_MINIMIZE_ON_DESKTOP'] = 'true'

    get submit_form_path(slug: submitter.slug)

    expect(response).to have_http_status(:ok)
    expect(submission_form['data-minimize-on-desktop']).to eq('true')
    # The rest of the element is untouched
    expect(submission_form['data-submitter']).to include(submitter.slug)
  end

  it 'ignores any other value' do
    ENV['PETSO_SIGNING_FORM_MINIMIZE_ON_DESKTOP'] = '1'

    get submit_form_path(slug: submitter.slug)

    expect(submission_form['data-minimize-on-desktop']).to be_nil
  end

  it 'does not touch other pages' do
    ENV['PETSO_SIGNING_FORM_MINIMIZE_ON_DESKTOP'] = 'true'

    get '/sign_in'

    expect(response.body).not_to include('data-minimize-on-desktop')
  end
end
