# frozen_string_literal: true

module Docsmith
  class Error < StandardError; end

  # Content is not a String and no content_extractor is configured.
  class InvalidContentField < Error; end
  # Every version is tagged, so none can be pruned to respect max_versions.
  class MaxVersionsExceeded < Error; end
  class VersionNotFound < Error; end
  class TagAlreadyExists < Error; end
  # include_parsed: true was used on content that is not valid JSON.
  class InvalidJsonContent < Error; end
  class InvalidHtmlSanitizer < Error; end
end
