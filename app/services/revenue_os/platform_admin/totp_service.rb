require 'openssl'
require 'securerandom'
require 'digest'
require 'uri'

module RevenueOS
  module PlatformAdmin
    class TotpService
      class InvalidStateError < StandardError; end
      class LockedError < StandardError; end

      BASE32_ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'.freeze
      STEP_SECONDS = 30
      DIGITS = 6
      DRIFT_STEPS = 1
      MAX_FAILED_ATTEMPTS = 5
      LOCKOUT_DURATION = 15.minutes
      RECOVERY_CODE_COUNT = 8
      ISSUER = 'DFS RevenueOS Platform Admin'.freeze

      def self.base32_encode(bytes)
        bits = bytes.b.unpack1('B*')
        bits.scan(/.{1,5}/).map do |chunk|
          BASE32_ALPHABET[chunk.ljust(5, '0').to_i(2)]
        end.join
      end

      def self.base32_decode(str)
        clean = str.to_s.upcase.gsub(/[^A-Z2-7]/, '')
        bits = clean.each_char.map do |ch|
          idx = BASE32_ALPHABET.index(ch)
          raise ArgumentError, 'Invalid Base32 character' if idx.nil?

          idx.to_s(2).rjust(5, '0')
        end.join
        usable = bits.length - (bits.length % 8)
        [bits[0, usable]].pack('B*')
      end

      def self.timestep_for(at = Time.current)
        at.to_i / STEP_SECONDS
      end

      def self.code_for(base32_secret, at: Time.current, timestep: nil)
        step = timestep || timestep_for(at)
        key = base32_decode(base32_secret)
        msg = [step].pack('Q>')
        hmac = OpenSSL::HMAC.digest('sha1', key, msg)
        offset = hmac.getbyte(19) & 0x0f
        binary = ((hmac.getbyte(offset) & 0x7f) << 24) |
                 ((hmac.getbyte(offset + 1) & 0xff) << 16) |
                 ((hmac.getbyte(offset + 2) & 0xff) << 8) |
                 (hmac.getbyte(offset + 3) & 0xff)
        format("%0#{DIGITS}d", binary % (10**DIGITS))
      end

      def self.enroll!(user:)
        raise ArgumentError, 'user must be a persisted User' unless user.is_a?(User) && user.persisted?

        ActiveRecord::Base.transaction do
          existing = RevenueOS::PlatformAdmin::MfaCredential.lock('FOR UPDATE').find_by(user_id: user.id)
          if existing&.enabled?
            raise InvalidStateError, 'MFA credential is already enabled for this user'
          end

          raw_secret = SecureRandom.random_bytes(20)
          base32_secret = base32_encode(raw_secret)
          sealed = RevenueOS::PlatformAdmin::SecretBox.seal(base32_secret)

          recovery_codes = Array.new(RECOVERY_CODE_COUNT) do
            raw = SecureRandom.hex(5).upcase
            "#{raw[0, 5]}-#{raw[5, 5]}"
          end
          digests = recovery_codes.map { |c| Digest::SHA256.hexdigest(normalize_recovery_code(c)) }

          cred = existing || RevenueOS::PlatformAdmin::MfaCredential.new(user: user)
          cred.update!(
            encrypted_totp_secret: sealed,
            recovery_code_digests: digests,
            enabled_at: nil,
            last_used_timestep: nil,
            failed_attempts: 0,
            locked_until: nil
          )

          RevenueOS::PlatformAdmin::AuditEntry.record!(
            event_type: 'platform_admin.mfa_enrolled',
            actor: user,
            target: cred,
            metadata: { recovery_codes_issued: RECOVERY_CODE_COUNT }
          )

          label = URI.encode_www_form_component("#{ISSUER}:#{user.email}")
          issuer_param = URI.encode_www_form_component(ISSUER)
          otpauth_uri = "otpauth://totp/#{label}?secret=#{base32_secret}&issuer=#{issuer_param}&digits=#{DIGITS}&period=#{STEP_SECONDS}"

          {
            credential: cred,
            totp_secret: base32_secret,
            otpauth_uri: otpauth_uri,
            recovery_codes: recovery_codes
          }
        end
      end

      def self.verify!(user:, code: nil, recovery_code: nil, at: Time.current)
        raise ArgumentError, 'user must be a persisted User' unless user.is_a?(User) && user.persisted?

        ActiveRecord::Base.transaction do
          cred = RevenueOS::PlatformAdmin::MfaCredential.lock('FOR UPDATE').find_by(user_id: user.id)
          return false unless cred

          if cred.locked?(at)
            raise LockedError, 'MFA credential is temporarily locked due to repeated failed attempts'
          end

          if recovery_code.present?
            return verify_recovery_code!(user, cred, recovery_code, at)
          end

          verify_totp_code!(user, cred, code, at)
        end
      end

      private_class_method def self.normalize_recovery_code(raw)
        raw.to_s.upcase.gsub(/[^A-Z0-9]/, '')
      end

      private_class_method def self.verify_totp_code!(user, cred, raw_code, at)
        candidate = raw_code.to_s.strip
        unless candidate.match?(/\A\d{#{DIGITS}}\z/)
          record_failure!(user, cred, at, 'invalid_format')
          return false
        end

        secret = RevenueOS::PlatformAdmin::SecretBox.open(cred.encrypted_totp_secret)
        current_step = timestep_for(at)
        matched_step = nil

        (-DRIFT_STEPS..DRIFT_STEPS).each do |offset|
          step = current_step + offset
          next if cred.last_used_timestep.present? && step <= cred.last_used_timestep

          expected = code_for(secret, timestep: step)
          if ActiveSupport::SecurityUtils.secure_compare(expected, candidate)
            matched_step = step
            break
          end
        end

        if matched_step
          cred.update!(
            enabled_at: cred.enabled_at || at,
            last_used_timestep: matched_step,
            failed_attempts: 0,
            locked_until: nil
          )
          RevenueOS::PlatformAdmin::AuditEntry.record!(
            event_type: 'platform_admin.mfa_verified',
            actor: user,
            target: cred,
            metadata: { method: 'totp' }
          )
          true
        else
          record_failure!(user, cred, at, 'totp_mismatch')
          false
        end
      end

      private_class_method def self.verify_recovery_code!(user, cred, raw_recovery, at)
        normalized = normalize_recovery_code(raw_recovery)
        if normalized.empty?
          record_failure!(user, cred, at, 'empty_recovery')
          return false
        end

        candidate_digest = Digest::SHA256.hexdigest(normalized)
        digests = Array(cred.recovery_code_digests)
        matched_idx = digests.index { |d| ActiveSupport::SecurityUtils.secure_compare(d.to_s, candidate_digest) }

        if matched_idx
          remaining = digests.dup
          remaining.delete_at(matched_idx)
          cred.update!(
            enabled_at: cred.enabled_at || at,
            recovery_code_digests: remaining,
            failed_attempts: 0,
            locked_until: nil
          )
          RevenueOS::PlatformAdmin::AuditEntry.record!(
            event_type: 'platform_admin.mfa_verified',
            actor: user,
            target: cred,
            metadata: { method: 'recovery_code', remaining_recovery_codes: remaining.size }
          )
          true
        else
          record_failure!(user, cred, at, 'recovery_mismatch')
          false
        end
      end

      private_class_method def self.record_failure!(user, cred, at, reason)
        next_attempts = cred.failed_attempts + 1
        lock_ts = next_attempts >= MAX_FAILED_ATTEMPTS ? at + LOCKOUT_DURATION : cred.locked_until
        cred.update!(failed_attempts: next_attempts, locked_until: lock_ts)

        RevenueOS::PlatformAdmin::AuditEntry.record!(
          event_type: 'platform_admin.mfa_failed',
          actor: user,
          target: cred,
          metadata: { reason: reason, failed_attempts: next_attempts, locked: lock_ts.present? }
        )
      end
    end
  end
end
