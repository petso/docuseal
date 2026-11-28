# frozen_string_literal: true

# Petso additions to the DocuSeal open-source edition. See PETSO.md.

# lib/ is not autoloaded yet while initializers run (upstream requires its own middlewares the same way).
require_relative '../../lib/petso/frame_ancestors_middleware'

# Must wrap the CSP middleware: it then sees the final policy and adjusts it. Placed inside it, it would add a
# policy first and Rails would skip writing the app's own one.
Rails.application.config.middleware.insert_before ActionDispatch::ContentSecurityPolicy::Middleware,
                                                  Petso::FrameAncestorsMiddleware
