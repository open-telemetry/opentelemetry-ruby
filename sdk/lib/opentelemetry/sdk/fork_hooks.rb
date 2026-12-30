# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
#
# SPDX-License-Identifier: Apache-2.0

module OpenTelemetry
  module SDK
    # @api private
    #
    # ForkHooks updates the default resource and the resources of the global
    # providers in forked processes, so that telemetry carries the process ID of
    # the child.
    module ForkHooks
      PROVIDERS = %i[tracer_provider meter_provider logger_provider].freeze
      private_constant :PROVIDERS

      # Installs the fork hooks on Process, idempotently.
      def self.attach!
        return if @attached || !Process.respond_to?(:_fork)

        Process.singleton_class.prepend(ForkHooks)
        @attached = true
      end

      # Replaces parent_pid, the process this one was forked from, in the resources.
      def self.after_fork(parent_pid)
        Resources::Resource.after_fork(parent_pid)
        PROVIDERS.each do |name|
          # The metrics and logs APIs are optional.
          next unless OpenTelemetry.respond_to?(name)

          provider = OpenTelemetry.public_send(name)
          provider.after_fork(parent_pid) if provider.respond_to?(:after_fork)
        end
      rescue StandardError => e
        OpenTelemetry.handle_error(exception: e, message: 'unexpected error in ForkHooks.after_fork')
      end

      # Wraps Process._fork to update the resources in the child process.
      def _fork
        parent_pid = Process.pid
        super.tap { ForkHooks.after_fork(parent_pid) unless Process.pid == parent_pid }
      end

      # Wraps Process.daemon, which forks without calling Process._fork.
      def daemon(...)
        parent_pid = Process.pid
        super.tap { ForkHooks.after_fork(parent_pid) unless Process.pid == parent_pid }
      end
    end
  end
end
