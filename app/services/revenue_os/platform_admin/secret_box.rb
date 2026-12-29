require 'openssl'
require 'securerandom'
require 'base64'
require 'digest'
require 'json'

module RevenueOS
  module PlatformAdmin
    class SecretBox
      class KeyError < StandardError; end
      class DecryptionError < StandardError; end

      ENVELOPE_VERSION = 1
      DOMAIN_SEPARATOR = 'dfs-revenueos-platform-admin-mfa-v1'.freeze

      def self.seal(plaintext)
        key = derive_key!
        cipher = OpenSSL::Cipher.new('aes-256-gcm')
        cipher.encrypt
        cipher.key = key
        iv = SecureRandom.random_bytes(12)
        cipher.iv = iv
        cipher.auth_data = DOMAIN_SEPARATOR

        ciphertext = cipher.update(plaintext.to_s.b) + cipher.final
        tag = cipher.auth_tag(16)

        JSON.generate(
          v: ENVELOPE_VERSION,
          iv: Base64.strict_encode64(iv),
          tag: Base64.strict_encode64(tag),
          ct: Base64.strict_encode64(ciphertext)
        )
      end

      def self.open(envelope_json)
        key = derive_key!
        parsed = JSON.parse(envelope_json.to_s)
        raise DecryptionError, 'Unsupported envelope version' unless parsed['v'] == ENVELOPE_VERSION

        iv = Base64.strict_decode64(parsed.fetch('iv'))
        tag = Base64.strict_decode64(parsed.fetch('tag'))
        ciphertext = Base64.strict_decode64(parsed.fetch('ct'))

        cipher = OpenSSL::Cipher.new('aes-256-gcm')
        cipher.decrypt
        cipher.key = key
        cipher.iv = iv
        cipher.auth_tag = tag
        cipher.auth_data = DOMAIN_SEPARATOR

        cipher.update(ciphertext) + cipher.final
      rescue JSON::ParserError, KeyError, ArgumentError, OpenSSL::Cipher::CipherError => e
        raise DecryptionError, "Unable to decrypt sealed secret: #{e.class}"
      end

      private_class_method def self.derive_key!
        env_key = ENV['PLATFORM_ADMIN_MFA_KEY'].to_s.strip
        if env_key.present?
          return [env_key].pack('H*') if env_key.match?(/\A[0-9a-fA-F]{64}\z/)
          return env_key.b if env_key.bytesize == 32
          if env_key.length < 32
            raise KeyError, 'PLATFORM_ADMIN_MFA_KEY must be a 64-char hex key, 32-byte key, or passphrase of at least 32 characters'
          end

          return Digest::SHA256.digest("#{DOMAIN_SEPARATOR}:env:#{env_key}")
        end

        if Rails.env.production?
          raise KeyError, 'PLATFORM_ADMIN_MFA_KEY is required in production'
        end

        unless Rails.env.development? || Rails.env.test?
          raise KeyError, 'PLATFORM_ADMIN_MFA_KEY is required in this environment'
        end

        skb = Rails.application.secret_key_base.to_s.strip
        raise KeyError, 'No MFA encryption key material configured' if skb.empty?

        Digest::SHA256.digest("#{DOMAIN_SEPARATOR}:skb:#{skb}")
      end
    end
  end
end
