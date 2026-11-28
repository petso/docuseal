# frozen_string_literal: true

module Petso
  # Applies an instance-specific stylesheet to the signing pages, so the form can match the app that frames it.
  #
  # When PETSO_SIGNING_FORM_CSS is the path of a CSS file, its content is inlined in a <style> tag at the end of the
  # <head> of the signing pages (the same pages as Petso::FrameAncestorsMiddleware). Every other page is untouched.
  # The DocuSeal attribution must stay visible (AGPLv3 Section 7(b) additional terms): the stylesheet may restyle
  # it but not hide it.
  class SigningFormStyleMiddleware
    def initialize(app)
      @app = app
    end

    def call(env)
      status, headers, body = @app.call(env)

      return [status, headers, body] unless FrameAncestorsMiddleware::SIGNING_PATH.match?(env['PATH_INFO'].to_s)
      return [status, headers, body] unless html?(headers)

      css = stylesheet
      return [status, headers, body] if css.blank?

      html = +''
      body.each { |chunk| html << chunk }
      body.close if body.respond_to?(:close)

      html = html.sub(%r{</head>}i) { "<style id=\"petso-signing-form-style\">#{css}</style></head>" }
      headers.delete('content-length')
      headers.delete('Content-Length')

      [status, headers, [html]]
    end

    private

    def html?(headers)
      content_type = headers['content-type'] || headers['Content-Type']
      content_type.to_s.start_with?('text/html')
    end

    def stylesheet
      path = ENV.fetch('PETSO_SIGNING_FORM_CSS', '')
      return if path.blank? || !File.file?(path)

      # A closing tag in the file would end the <style> element early.
      File.read(path).gsub(%r{</style}i, '<\/style')
    end
  end
end
