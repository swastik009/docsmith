# frozen_string_literal: true

module Docsmith
  module Diff
    module Renderers
      # HTML renderers by content type. Add one with config.register_diff_renderer.
      class Registry
        @renderers = {}

        class << self
          def register(content_type, renderer_class)
            @renderers[content_type.to_s] = renderer_class
          end

          def for(content_type)
            @renderers.fetch(content_type.to_s, Base)
          end

          def all = @renderers.dup

          # For test isolation.
          def reset!
            @renderers = {}
          end
        end
      end
    end
  end
end
