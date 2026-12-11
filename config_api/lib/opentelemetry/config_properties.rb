# frozen_string_literal: true

# Copyright The OpenTelemetry Authors
#
# SPDX-License-Identifier: Apache-2.0

module OpenTelemetry
  # Read-only view of one mapping node from a declarative configuration file.
  #
  # Getters take a key path, like Hash#dig, and return nil when any key along
  # the path is missing or null. Use {#key?} to tell a null value from a missing
  # one. A present value of the wrong type raises {TypeMismatchError}.
  #
  # @example
  #   properties = OpenTelemetry::ConfigProperties.new(
  #     'endpoint' => 'http://localhost:4318',
  #     'http' => { 'client' => { 'request_captured_headers' => ['x-id'] } }
  #   )
  #   properties.string('endpoint') # => "http://localhost:4318"
  #   properties.string_array('http', 'client', 'request_captured_headers') # => ["x-id"]
  #   properties.integer('timeout', default: 10_000) # => 10000
  class ConfigProperties
    # Raised when a property is present but its value has the wrong type.
    class TypeMismatchError < OpenTelemetry::Error; end

    # @param hash [Hash{String => Object}, nil] a parsed YAML mapping node; nil is empty
    def initialize(hash)
      raise ArgumentError, "expected a Hash, got #{hash.class}" unless hash.nil? || hash.is_a?(Hash)

      @node = deep_freeze(hash || {})
      @path = [].freeze
      @read = Set.new
    end

    # @return [String, nil]
    def string(*path, default: nil)
      scalar(path, 'string', default) { |v| v.is_a?(String) }
    end

    # @return [Boolean, nil]
    def boolean(*path, default: nil)
      scalar(path, 'boolean', default) { |v| [true, false].include?(v) }
    end

    # @return [Integer, nil]
    def integer(*path, default: nil)
      scalar(path, 'integer', default) { |v| v.is_a?(Integer) }
    end

    # Accepts integers, since YAML parses +1+ as an Integer.
    #
    # @return [Float, nil]
    def float(*path, default: nil)
      scalar(path, 'float', default) { |v| v.is_a?(Float) || v.is_a?(Integer) }&.to_f
    end

    # @return [Array<String>, nil]
    def string_array(*path, default: nil)
      scalar(path, 'array of strings', default) { |v| array_of?(v) { |e| e.is_a?(String) } }
    end

    # @return [Array<Boolean>, nil]
    def boolean_array(*path, default: nil)
      scalar(path, 'array of booleans', default) { |v| array_of?(v) { |e| [true, false].include?(e) } }
    end

    # @return [Array<Integer>, nil]
    def integer_array(*path, default: nil)
      scalar(path, 'array of integers', default) { |v| array_of?(v) { |e| e.is_a?(Integer) } }
    end

    # @return [Array<Float>, nil]
    def float_array(*path, default: nil)
      scalar(path, 'array of floats', default) { |v| array_of?(v) { |e| e.is_a?(Float) || e.is_a?(Integer) } }&.map(&:to_f)
    end

    # Returns the mapping at +path+. Reads through the result count towards this
    # instance's {#unread_paths}.
    #
    # @return [ConfigProperties, nil]
    def properties(*path)
      value = lookup(path, 'mapping', mark_read: false) { |v| v.is_a?(Hash) }
      value && child(value, path)
    end

    # @return [Array<ConfigProperties>, nil]
    def properties_list(*path)
      value = lookup(path, 'array of mappings', mark_read: false) { |v| array_of?(v) { |e| e.is_a?(Hash) } }
      value&.each_with_index&.map { |hash, index| child(hash, path + [index]) }
    end

    # Whether the property at +path+ is present, including when its value is null.
    def key?(*path)
      validate_path(path)
      parent = path[0...-1].reduce(@node) { |node, key| node.is_a?(Hash) ? node[key] : (return false) }
      parent.is_a?(Hash) && parent.key?(path.last)
    end

    # @return [Array<String>] the keys of this mapping
    def keys
      @node.keys
    end

    # Whether this mapping has no properties.
    def empty?
      @node.empty?
    end

    # Returns the frozen underlying Hash and marks the whole node as read.
    #
    # @return [Hash{String => Object}]
    def to_h
      @read << @path
      @node
    end

    # Returns the paths of leaf properties under this node that no getter read,
    # e.g. for warning about properties a component does not support. Paths
    # start from the root mapping and use Integers for list indexes.
    #
    # @return [Array<Array<String, Integer>>]
    def unread_paths
      leaf_paths(@node, @path).reject { |leaf| leaf.length.downto(0).any? { |n| @read.include?(leaf.first(n)) } }
    end

    protected

    attr_writer :node, :path, :read

    private

    def scalar(path, expected, default, &)
      value = lookup(path, expected, &)
      value.nil? ? default : value
    end

    def lookup(path, expected, mark_read: true)
      validate_path(path)
      @read << (@path + path) if mark_read

      value = path.each_with_index.reduce(@node) do |node, (key, index)|
        return nil if node.nil?
        raise TypeMismatchError, mismatch('mapping', path.first(index), node) unless node.is_a?(Hash)

        node[key]
      end

      return nil if value.nil?
      return value if yield(value)

      raise TypeMismatchError, mismatch(expected, path, value)
    end

    def child(hash, relative_path)
      self.class.allocate.tap do |properties|
        properties.node = hash
        properties.path = (@path + relative_path).freeze
        properties.read = @read
      end
    end

    def validate_path(path)
      raise ArgumentError, 'key path must not be empty' if path.empty?
      raise ArgumentError, 'keys must be Strings' unless path.all?(String)
    end

    def array_of?(value, &)
      value.is_a?(Array) && value.all?(&)
    end

    def leaf_paths(value, path)
      case value
      when Hash then value.flat_map { |key, v| leaf_paths(v, path + [key]) }
      when Array
        if value.any? && value.all?(Hash)
          value.each_with_index.flat_map { |v, index| leaf_paths(v, path + [index]) }
        else
          [path]
        end
      else [path]
      end
    end

    def mismatch(expected, relative_path, value)
      "expected #{expected} at #{format_path(@path + relative_path)}, got #{value.class}"
    end

    def format_path(path)
      path.each_with_object(+'') do |key, out|
        if key.is_a?(Integer)
          out << "[#{key}]"
        else
          out << '.' unless out.empty?
          out << key
        end
      end
    end

    def deep_freeze(value)
      case value
      when Hash then value.to_h { |k, v| [k, deep_freeze(v)] }.freeze
      when Array then value.map { |v| deep_freeze(v) }.freeze
      when String then value.dup.freeze
      else value
      end
    end
  end
end
