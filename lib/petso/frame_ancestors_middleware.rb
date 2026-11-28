# frozen_string_literal: true

module Petso
  # Lets the Petso adopter app show the signing form in an iframe.
  #
  # Rails sends `X-Frame-Options: SAMEORIGIN`, which forbids any other site from framing the pages. For the
  # signing pages only, and only when PETSO_FRAME_ANCESTORS lists allowed origins (comma or space separated,
  # e.g. "https://adoptant.petso.fr"), this replaces it with a `frame-ancestors` CSP directive limited to them.
  # Every other page keeps the default protection.
  class FrameAncestorsMiddleware
    SIGNING_PATH = %r{\A/(s|d)/[^/]+(/completed)?/?\z|\A/success/?\z}
    ORIGIN = %r{\Ahttps://[a-z0-9.-]+(:\d+)?\z|\Ahttp://localhost(:\d+)?\z}

    def initialize(app)
      @app = app
    end

    def call(env)
      status, headers, body = @app.call(env)

      allow_framing!(headers) if SIGNING_PATH.match?(env['PATH_INFO'].to_s) && allowed_origins.any?

      [status, headers, body]
    end

    private

    def allowed_origins
      ENV.fetch('PETSO_FRAME_ANCESTORS', '').split(/[\s,;]+/).grep(ORIGIN)
    end

    def allow_framing!(headers)
      headers.delete('x-frame-options')
      headers.delete('X-Frame-Options')

      directive = "frame-ancestors 'self' #{allowed_origins.join(' ')}"
      csp_key = headers.keys.find { |key| key.casecmp?('content-security-policy') }

      if csp_key
        policy = headers[csp_key].split(';').map(&:strip).grep_v(/\Aframe-ancestors\b/i).compact_blank
        headers[csp_key] = [*policy, directive].join('; ')
      else
        headers['content-security-policy'] = directive
      end
    end
  end
end
