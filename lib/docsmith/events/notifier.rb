# frozen_string_literal: true

module Docsmith
  module Events
    module Notifier
      # Runs config.on hooks, inside an ActiveSupport::Notifications event
      # named "<event_name>.docsmith".
      # @return [Docsmith::Events::Event]
      def self.instrument(event_name, **payload)
        event = Event.new(**payload)
        ActiveSupport::Notifications.instrument("#{event_name}.docsmith", payload) do
          Docsmith.configuration.hooks_for(event_name).each { |hook| hook.call(event) }
        end
        event
      end
    end
  end
end
