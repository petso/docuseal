# frozen_string_literal: true

# Petso additions to the DocuSeal open-source edition. See PETSO.md.

# lib/ is not autoloaded yet while initializers run (upstream requires its own middlewares the same way).
require_relative '../../lib/petso/frame_ancestors_middleware'
require_relative '../../lib/petso/signing_form_style_middleware'

# Must wrap the CSP middleware: it then sees the final policy and adjusts it. Placed inside it, it would add a
# policy first and Rails would skip writing the app's own one.
Rails.application.config.middleware.insert_before ActionDispatch::ContentSecurityPolicy::Middleware,
                                                  Petso::FrameAncestorsMiddleware

# Inlines the instance stylesheet (PETSO_SIGNING_FORM_CSS) into the signing pages.
Rails.application.config.middleware.insert_before Petso::FrameAncestorsMiddleware, Petso::SigningFormStyleMiddleware
