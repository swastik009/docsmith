# frozen_string_literal: true

module Docsmith
  module AutoSave
    # @param document [Docsmith::Document]
    # @param config [Hash] resolved config
    # @return [Boolean] true if a version was created less than config[:debounce] seconds ago
    def self.within_debounce?(document, config)
      last_saved = document.last_versioned_at
      !last_saved.nil? && Time.current < last_saved + config[:debounce].to_i
    end
  end
end
