# frozen_string_literal: true

module Docsmith
  module Diff
    module Parsers
      # "Hello world\n\nFoo" => ["Hello", "world", "\n\n", "Foo"]
      class Markdown < Renderers::Base
        WORD_OR_NEWLINES = /\S+|\n+/

        def tokenize(content)
          scan_with_offsets(content, WORD_OR_NEWLINES)
        end
      end
    end
  end
end
