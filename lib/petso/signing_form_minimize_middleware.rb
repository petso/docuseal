# frozen_string_literal: true

module Petso
  # On a computer, opens the signing form with its sheet folded behind a "Continue" button, so the signer can read
  # the document before filling it in. Phones and tablets keep DocuSeal's behaviour (the sheet opens at once).
  #
  # Enabled by PETSO_SIGNING_FORM_MINIMIZE_ON_DESKTOP=true: the signing pages (the same pages as
  # Petso::FrameAncestorsMiddleware) then get data-minimize-on-desktop="true" on their <submission-form> element, and
  # the form (app/javascript/submission_form/form.vue) starts folded when the main pointer is a mouse or a trackpad.
  # Adding the attribute here leaves DocuSeal's views untouched.
  class SigningFormMinimizeMiddleware
    FORM_TAG = /<submission-form(?=[\s>])/

    def initialize(app)
      @app = app
    end

    def call(env)
      status, headers, body = @app.call(env)

      return [status, headers, body] unless enabled?
      return [status, headers, body] unless FrameAncestorsMiddleware::SIGNING_PATH.match?(env['PATH_INFO'].to_s)
      return [status, headers, body] unless html?(headers)

      html = +''
      body.each { |chunk| html << chunk }
      body.close if body.respond_to?(:close)

      html = html.sub(FORM_TAG) { '<submission-form data-minimize-on-desktop="true"' }
      headers.delete('content-length')
      headers.delete('Content-Length')

      [status, headers, [html]]
    end

    private

    def enabled?
      ENV.fetch('PETSO_SIGNING_FORM_MINIMIZE_ON_DESKTOP', '') == 'true'
    end

    def html?(headers)
      content_type = headers['content-type'] || headers['Content-Type']
      content_type.to_s.start_with?('text/html')
    end
  end
end
