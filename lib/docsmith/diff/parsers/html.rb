# frozen_string_literal: true

module Docsmith
  module Diff
    module Parsers
      # Keeps each tag whole: '<p class="x">Hello world</p>' => ['<p class="x">', "Hello", "world", "</p>"]
      class Html < Renderers::Base
        TAG_OR_WORD = /<[^>]+>|[^\s<>]+/

        def tokenize(content)
          scan_with_offsets(content, TAG_OR_WORD)
        end
      end
    end
  end
end
