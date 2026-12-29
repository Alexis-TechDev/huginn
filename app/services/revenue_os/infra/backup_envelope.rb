require 'openssl'
require 'digest'
require 'securerandom'
require 'json'
require 'base64'
require 'time'

module RevenueOS
  module Infra
    class BackupEnvelope
      class InvalidPassphraseError < StandardError; end
      class DecryptionError < StandardError; end

      ENVELOPE_VERSION = 1
      KDF_NAME = 'pbkdf2-hmac-sha256'.freeze
      CIPHER_NAME = 'aes-256-gcm'.freeze
      MIN_ITERATIONS = 310_000
      MIN_PASSPHRASE_LENGTH = 16
      KEY_BYTES = 32
      SALT_BYTES = 16
      IV_BYTES = 12
      TAG_BYTES = 16

      def self.encrypt(plaintext_bytes:, passphrase:, metadata: {})
        validate_passphrase!(passphrase)
        data = plaintext_bytes.to_s.b
        meta = metadata.is_a?(Hash) ? metadata.transform_keys(&:to_s) : {}

        salt = SecureRandom.random_bytes(SALT_BYTES)
        iv = SecureRandom.random_bytes(IV_BYTES)
        key = derive_key(passphrase, salt: salt, iterations: MIN_ITERATIONS)
        plaintext_sha256 = Digest::SHA256.hexdigest(data)
        created_at = Time.now.utc.iso8601

        aad = canonical_aad(
          version: ENVELOPE_VERSION,
          kdf: KDF_NAME,
          iterations: MIN_ITERATIONS,
          cipher: CIPHER_NAME,
          plaintext_sha256: plaintext_sha256,
          metadata: meta,
          created_at: created_at
        )

        cipher = OpenSSL::Cipher.new(CIPHER_NAME)
        cipher.encrypt
        cipher.key = key
        cipher.iv = iv
        cipher.auth_data = aad

        ciphertext = cipher.update(data) + cipher.final
        tag = cipher.auth_tag(TAG_BYTES)

        JSON.generate(
          version: ENVELOPE_VERSION,
          kdf: KDF_NAME,
          iterations: MIN_ITERATIONS,
          cipher: CIPHER_NAME,
          salt: Base64.strict_encode64(salt),
          iv: Base64.strict_encode64(iv),
          auth_tag: Base64.strict_encode64(tag),
          plaintext_sha256: plaintext_sha256,
          metadata: meta,
          created_at: created_at,
          ciphertext: Base64.strict_encode64(ciphertext)
        )
      end

      def self.decrypt(envelope_json:, passphrase:)
        validate_passphrase!(passphrase)
        parsed = JSON.parse(envelope_json.to_s)
        raise DecryptionError, 'Envelope must be a JSON object' unless parsed.is_a?(Hash)

        version = parsed['version']
        kdf = parsed['kdf']
        iterations = parsed['iterations'].to_i
        cipher_name = parsed['cipher']
        raise DecryptionError, 'Unsupported envelope version' unless version == ENVELOPE_VERSION
        raise DecryptionError, 'Unsupported KDF' unless kdf == KDF_NAME
        raise DecryptionError, 'Insufficient KDF iterations' unless iterations >= MIN_ITERATIONS
        raise DecryptionError, 'Unsupported cipher' unless cipher_name == CIPHER_NAME

        salt = Base64.strict_decode64(parsed.fetch('salt'))
        iv = Base64.strict_decode64(parsed.fetch('iv'))
        tag = Base64.strict_decode64(parsed.fetch('auth_tag'))
        ciphertext = Base64.strict_decode64(parsed.fetch('ciphertext'))
        expected_sha = parsed.fetch('plaintext_sha256').to_s
        meta = parsed.fetch('metadata')
        created_at = parsed.fetch('created_at').to_s
        raise DecryptionError, 'Invalid metadata format' unless meta.is_a?(Hash)

        key = derive_key(passphrase, salt: salt, iterations: iterations)
        aad = canonical_aad(
          version: version,
          kdf: kdf,
          iterations: iterations,
          cipher: cipher_name,
          plaintext_sha256: expected_sha,
          metadata: meta,
          created_at: created_at
        )

        cipher = OpenSSL::Cipher.new(CIPHER_NAME)
        cipher.decrypt
        cipher.key = key
        cipher.iv = iv
        cipher.auth_tag = tag
        cipher.auth_data = aad

        plaintext = cipher.update(ciphertext) + cipher.final
        actual_sha = Digest::SHA256.hexdigest(plaintext)
        unless actual_sha.bytesize == expected_sha.bytesize && OpenSSL.fixed_length_secure_compare(actual_sha, expected_sha)
          raise DecryptionError, 'Plaintext SHA-256 integrity verification failed'
        end

        {
          plaintext_bytes: plaintext,
          plaintext_sha256: actual_sha,
          metadata: meta,
          created_at: created_at
        }
      rescue JSON::ParserError, KeyError, ArgumentError, OpenSSL::Cipher::CipherError => e
        raise DecryptionError, "Failed to decrypt backup envelope: #{e.class}"
      end

      private_class_method def self.validate_passphrase!(passphrase)
        str = passphrase.to_s
        if str.strip.empty? || str.length < MIN_PASSPHRASE_LENGTH
          raise InvalidPassphraseError, "Backup passphrase must be at least #{MIN_PASSPHRASE_LENGTH} characters"
        end
      end

      private_class_method def self.derive_key(passphrase, salt:, iterations:)
        OpenSSL::KDF.pbkdf2_hmac(
          passphrase.to_s.b,
          salt: salt,
          iterations: iterations,
          length: KEY_BYTES,
          hash: 'sha256'
        )
      end

      private_class_method def self.canonical_aad(version:, kdf:, iterations:, cipher:, plaintext_sha256:, metadata:, created_at:)
        JSON.generate(
          version: version,
          kdf: kdf,
          iterations: iterations,
          cipher: cipher,
          plaintext_sha256: plaintext_sha256,
          metadata: metadata.sort.to_h,
          created_at: created_at
        )
      end
    end
  end
end
