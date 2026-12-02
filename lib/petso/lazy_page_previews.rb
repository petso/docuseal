# frozen_string_literal: true

module Petso
  # Templates created through POST /api/templates/pdf only render their first page image up front.
  #
  # Upstream renders up to 15 page images while the request waits (about 2 s per page on our server), so a 10-page
  # adoption certificate took 15-25 s to create and the Petso backend request timed out. The signing form already
  # asks /preview/:signed_key/:page for any page that has no image yet and renders it then, the same way upstream
  # handles documents longer than 15 pages, so the other pages appear as the signer scrolls.
  module LazyPagePreviews
    THREAD_KEY = :petso_max_preview_pages

    module_function

    # Index of the last page to render, as ProcessDocument's `max_pages` (0 = first page only).
    def with_max_pages(max_pages)
      previous = Thread.current[THREAD_KEY]
      Thread.current[THREAD_KEY] = max_pages
      yield
    ensure
      Thread.current[THREAD_KEY] = previous
    end

    # Prepended to Templates::ProcessDocument's singleton class: applies the limit set by `with_max_pages`
    # unless the caller passed its own.
    module ProcessDocumentLimit
      def call(attachment, data, **options)
        max_pages = Thread.current[LazyPagePreviews::THREAD_KEY]
        options = options.merge(max_pages:) if max_pages && !options.key?(:max_pages)

        super
      end
    end
  end
end
