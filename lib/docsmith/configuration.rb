# frozen_string_literal: true

module Docsmith
  # Settings from a per-class docsmith_config block.
  class ClassConfig
    KEYS = %i[content_field content_type auto_save debounce max_versions content_extractor].freeze

    attr_reader :settings

    def initialize
      @settings = {}
    end

    KEYS.each do |key|
      define_method(key) { |val| @settings[key] = val }
    end
  end

  # Global settings, set via Docsmith.configure.
  class Configuration
    DEFAULTS = {
      content_field:     :body,
      content_type:      :markdown,
      auto_save:         true,
      debounce:          30, # seconds
      max_versions:      nil,
      content_extractor: nil
    }.freeze

    # Per-class key => global attribute
    GLOBAL_KEY_MAP = {
      content_field:     :default_content_field,
      content_type:      :default_content_type,
      auto_save:         :auto_save,
      debounce:          :default_debounce,
      max_versions:      :max_versions,
      content_extractor: :content_extractor
    }.freeze

    attr_accessor(*GLOBAL_KEY_MAP.values)

    # What render(:html) does with stored HTML, which is untrusted:
    #   nil (default)  escape it
    #   #call(html)    your sanitizer, e.g. Rails::HTML5::SafeListSanitizer
    #   :unsafe_raw    output verbatim; only for HTML you produce yourself
    attr_accessor :html_sanitizer

    def initialize
      GLOBAL_KEY_MAP.each { |key, attribute| public_send("#{attribute}=", DEFAULTS[key]) }
      @hooks = Hash.new { |h, k| h[k] = [] }
    end

    # Never had any effect. Kept so 0.2.0 initializers that set it still boot.
    def table_prefix=(_value)
      warn "[docsmith] config.table_prefix has no effect and will be removed"
    end

    # Use a custom class for Diff::Result#to_html on this content type.
    # @param renderer_class [Class] responds to #render_html(edits, old_content, new_content)
    def register_diff_renderer(content_type, renderer_class)
      Diff::Renderers::Registry.register(content_type, renderer_class)
    end

    # Run a block, synchronously, on an event such as :version_created.
    # @yield [Docsmith::Events::Event]
    def on(event_name, &block)
      @hooks[event_name] << block
    end

    def hooks_for(event_name)
      @hooks[event_name]
    end

    # Per-class settings over global config over DEFAULTS, resolved at read time.
    # @return [Hash]
    def self.resolve(class_settings, global_config)
      resolved = DEFAULTS.to_h do |key, default|
        global = global_config&.public_send(GLOBAL_KEY_MAP[key])
        [key, class_settings.fetch(key) { global.nil? ? default : global }]
      end
      resolved.merge(debounce: resolved[:debounce].to_i)
    end
  end
end
