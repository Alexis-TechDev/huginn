# Be sure to restart your server when you modify this file.

# Define an application-wide content security policy
# For further information see the following documentation
# https://developer.mozilla.org/en-US/docs/Web/HTTP/Headers/Content-Security-Policy

# Enforced global baseline Content Security Policy (Stage 16.5 Track C).
# Controller-level stricter CSP headers (e.g., PlatformAdmin, Workspace) take precedence.
Rails.application.config.content_security_policy do |policy|
  policy.base_uri        :self
  policy.object_src      :none
  policy.frame_ancestors :none
  policy.form_action     :self
end

# If you are using UJS then enable automatic nonce generation
# Rails.application.config.content_security_policy_nonce_generator = -> request { SecureRandom.base64(16) }

# Set the nonce only to specific directives
# Rails.application.config.content_security_policy_nonce_directives = %w(script-src)

# Report CSP violations to a specified URI
# For further information see the following documentation:
# https://developer.mozilla.org/en-US/docs/Web/HTTP/Headers/Content-Security-Policy-Report-Only
# Rails.application.config.content_security_policy_report_only = true
