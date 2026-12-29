require 'active_support/cache'
require 'json'
require 'base64'

module RevenueOS
  module Infra
    class PgCacheStore < ActiveSupport::Cache::Store
      TABLE_NAME = 'revenue_os_cache_entries'.freeze
      MAX_VALUE_BYTES = 1_048_576

      def self.supports_cache_versioning?
        true
      end

      def initialize(options = nil)
        super(options)
      end

      def increment(name, amount = 1, options = nil)
        options = merged_options(options)
        key = normalize_key(name, options)
        delta = Integer(amount)
        now = Time.current
        expires_in = options[:expires_in]

        with_pg_connection do |conn|
          conn.transaction(requires_new: true) do
            # Ensure row exists before locking so concurrent first-writers serialize cleanly
            seed_entry = ActiveSupport::Cache::Entry.new(0, expires_in: expires_in)
            seed_bytes = serialize_entry!(seed_entry)
            seed_exp = expires_in ? (now + expires_in) : nil
            conn.exec_query(
              "INSERT INTO #{TABLE_NAME} (key, value, expires_at, updated_at) VALUES ($1, $2, $3, $4) ON CONFLICT (key) DO NOTHING",
              'PgCacheStore Seed',
              [
                bind_str('key', key),
                bind_bin('value', seed_bytes, conn),
                bind_time('expires_at', seed_exp),
                bind_time('updated_at', now)
              ]
            )

            row = conn.exec_query(
              "SELECT value, expires_at FROM #{TABLE_NAME} WHERE key = $1 FOR UPDATE",
              'PgCacheStore Lock',
              [bind_str('key', key)]
            ).first

            current_val = 0
            next_exp = seed_exp
            if row
              exp_time = parse_db_time(row['expires_at'])
              if exp_time.nil? || exp_time > now
                entry = deserialize_entry(conn.unescape_bytea(row['value']))
                current_val = entry&.value.to_i
                next_exp = exp_time || seed_exp
              end
            end

            next_val = current_val + delta
            remaining_ttl = next_exp ? [next_exp - now, 0.001].max : nil
            updated_entry = ActiveSupport::Cache::Entry.new(next_val, expires_in: remaining_ttl)
            updated_bytes = serialize_entry!(updated_entry)

            conn.exec_query(
              "UPDATE #{TABLE_NAME} SET value = $1, expires_at = $2, updated_at = $3 WHERE key = $4",
              'PgCacheStore Increment',
              [
                bind_bin('value', updated_bytes, conn),
                bind_time('expires_at', next_exp),
                bind_time('updated_at', now),
                bind_str('key', key)
              ]
            )

            next_val
          end
        end
      end

      def decrement(name, amount = 1, options = nil)
        increment(name, -Integer(amount), options)
      end

      def prune_expired!(now = Time.current)
        with_pg_connection do |conn|
          result = conn.exec_delete(
            "DELETE FROM #{TABLE_NAME} WHERE expires_at IS NOT NULL AND expires_at <= $1",
            'PgCacheStore Prune',
            [bind_time('expires_at', now)]
          )
          result.to_i
        end
      end

      private

      def read_entry(key, **options)
        now = Time.current
        with_pg_connection do |conn|
          row = conn.exec_query(
            "SELECT value, expires_at FROM #{TABLE_NAME} WHERE key = $1 LIMIT 1",
            'PgCacheStore Read',
            [bind_str('key', key.to_s)]
          ).first
          return nil unless row

          exp_time = parse_db_time(row['expires_at'])
          return nil if exp_time && exp_time <= now

          deserialize_entry(conn.unescape_bytea(row['value']))
        end
      end

      def write_entry(key, entry, **options)
        now = Time.current
        raw = serialize_entry!(entry)
        exp_time = if entry.respond_to?(:expires_at) && entry.expires_at
                     Time.at(entry.expires_at).utc
                   elsif options[:expires_in]
                     now + options[:expires_in]
                   end

        with_pg_connection do |conn|
          conn.exec_query(
            "INSERT INTO #{TABLE_NAME} (key, value, expires_at, updated_at) VALUES ($1, $2, $3, $4) " \
            'ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, expires_at = EXCLUDED.expires_at, updated_at = EXCLUDED.updated_at',
            'PgCacheStore Write',
            [
              bind_str('key', key.to_s),
              bind_bin('value', raw, conn),
              bind_time('expires_at', exp_time),
              bind_time('updated_at', now)
            ]
          )
        end
        true
      end

      def delete_entry(key, **options)
        with_pg_connection do |conn|
          deleted = conn.exec_delete(
            "DELETE FROM #{TABLE_NAME} WHERE key = $1",
            'PgCacheStore Delete',
            [bind_str('key', key.to_s)]
          )
          deleted.to_i > 0
        end
      end

      ENVELOPE_VERSION = 1

      def serialize_entry!(entry)
        payload = {
          'v' => ENVELOPE_VERSION,
          'val' => encode_typed(entry.value),
          'exp' => entry.respond_to?(:expires_at) ? entry.expires_at : nil,
          'ver' => entry.respond_to?(:version) ? encode_typed(entry.version) : { 't' => 'nil' }
        }
        dumped = JSON.generate(payload).b
        if dumped.bytesize > MAX_VALUE_BYTES
          raise ArgumentError, "Cache entry exceeds maximum size of #{MAX_VALUE_BYTES} bytes"
        end

        dumped
      end

      def deserialize_entry(bytes)
        return nil if bytes.nil? || bytes.empty?
        return nil if bytes.bytesize > MAX_VALUE_BYTES

        parsed = JSON.parse(bytes.to_s)
        return nil unless parsed.is_a?(Hash) && parsed['v'] == ENVELOPE_VERSION
        return nil unless parsed.key?('val')

        value = decode_typed(parsed['val'])
        version = parsed.key?('ver') ? decode_typed(parsed['ver']) : nil
        exp = parsed['exp']
        expires_in = if exp.is_a?(Numeric)
                       remaining = exp.to_f - Time.now.to_f
                       return nil if remaining <= 0

                       remaining
                     end

        ActiveSupport::Cache::Entry.new(value, expires_in: expires_in, version: version)
      rescue JSON::ParserError, TypeError, ArgumentError
        nil
      end

      def encode_typed(obj)
        case obj
        when NilClass
          { 't' => 'nil' }
        when TrueClass, FalseClass
          { 't' => 'bool', 'v' => obj }
        when Integer
          { 't' => 'int', 'v' => obj }
        when Float
          raise ArgumentError, 'Unsupported non-finite float in cache entry' unless obj.finite?

          { 't' => 'float', 'v' => obj }
        when String
          if obj.encoding == Encoding::UTF_8 && obj.valid_encoding?
            { 't' => 'str', 'v' => obj }
          else
            { 't' => 'bin', 'v' => Base64.strict_encode64(obj.b) }
          end
        when Symbol
          { 't' => 'sym', 'v' => obj.to_s }
        when Array
          { 't' => 'arr', 'v' => obj.map { |item| encode_typed(item) } }
        when Hash
          { 't' => 'hash', 'v' => obj.map { |k, v| [encode_typed(k), encode_typed(v)] } }
        else
          raise ArgumentError, "Unsupported cache value type: #{obj.class}"
        end
      end

      def decode_typed(node)
        raise ArgumentError, 'Invalid typed cache node' unless node.is_a?(Hash)

        case node['t']
        when 'nil'
          nil
        when 'bool'
          val = node['v']
          raise ArgumentError, 'Invalid bool node' unless val == true || val == false

          val
        when 'int'
          val = node['v']
          raise ArgumentError, 'Invalid int node' unless val.is_a?(Integer)

          val
        when 'float'
          val = node['v']
          raise ArgumentError, 'Invalid float node' unless val.is_a?(Numeric)

          val.to_f
        when 'str'
          val = node['v']
          raise ArgumentError, 'Invalid str node' unless val.is_a?(String)

          val
        when 'bin'
          val = node['v']
          raise ArgumentError, 'Invalid bin node' unless val.is_a?(String)

          Base64.strict_decode64(val)
        when 'sym'
          val = node['v']
          raise ArgumentError, 'Invalid sym node' unless val.is_a?(String)

          val.to_sym
        when 'arr'
          val = node['v']
          raise ArgumentError, 'Invalid arr node' unless val.is_a?(Array)

          val.map { |item| decode_typed(item) }
        when 'hash'
          val = node['v']
          raise ArgumentError, 'Invalid hash node' unless val.is_a?(Array)

          val.each_with_object({}) do |pair, acc|
            raise ArgumentError, 'Invalid hash pair' unless pair.is_a?(Array) && pair.size == 2

            acc[decode_typed(pair[0])] = decode_typed(pair[1])
          end
        else
          raise ArgumentError, "Unsupported cache type tag: #{node['t'].inspect}"
        end
      end

      def parse_db_time(val)
        return nil if val.nil?
        return val if val.is_a?(Time) || val.is_a?(ActiveSupport::TimeWithZone)

        Time.zone ? Time.zone.parse(val.to_s) : Time.parse(val.to_s)
      end

      def with_pg_connection(&block)
        ActiveRecord::Base.connection_pool.with_connection(&block)
      end

      def bind_str(name, val)
        ActiveRecord::Relation::QueryAttribute.new(name, val.to_s, ActiveRecord::Type::String.new)
      end

      def bind_bin(name, val, _conn)
        ActiveRecord::Relation::QueryAttribute.new(name, val, ActiveRecord::Type::Binary.new)
      end

      def bind_time(name, val)
        ActiveRecord::Relation::QueryAttribute.new(name, val, ActiveRecord::Type::DateTime.new)
      end
    end
  end
end
