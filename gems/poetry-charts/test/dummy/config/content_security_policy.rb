# frozen_string_literal: true

# The Content Security Policy the docs tell an app to set (Installation,
# "Content Security Policy"): the policy a new Rails app ships commented
# out, with its nonce on scripts and styles, and the one directive that
# lets a style attribute through. Loaded only when a run asks for it
# (rake test:content_security_policy); every other run is a host with no
# policy, as before.
#
# One nonce for the life of the process: a nonce has to outlast the
# request under Turbo, and this host keeps no session to hold one.
nonce = SecureRandom.base64(16)

Dummy::Application.configure do
  config.content_security_policy do |policy|
    policy.default_src :self, :https
    policy.font_src    :self, :https, :data
    policy.img_src     :self, :https, :data
    policy.object_src  :none
    policy.script_src  :self, :https
    policy.style_src   :self, :https
    policy.style_src_attr :unsafe_inline
  end
  config.content_security_policy_nonce_generator = ->(_request) { nonce }
  config.content_security_policy_nonce_directives = %w[script-src style-src]
end
