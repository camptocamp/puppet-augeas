# frozen_string_literal: true

require 'puppet/util/selinux'

# On systems with SELinux, puppet runs with the Ruby and the augeas library of the openvox-agent
# (or puppet-agent) package in /opt/puppetlabs/puppet. That augeas is built without SELinux
# support: it saves a file by replacing it, and the new file gets the default label of its
# directory, e.g. /etc/group gets etc_t instead of passwd_file_t and groupadd can no longer open it.
#
# This provider sets the default label of each file augeas saved, as restorecon does. Remove it
# once that package ships an augeas with SELinux support.
Puppet::Type.type(:augeas).provide(:augeas_selinux, parent: Puppet::Type.type(:augeas).provider(:augeas)) do
  desc 'The Augeas provider, restoring the SELinux context of saved files'

  include Puppet::Util::SELinux

  confine feature: :augeas
  confine feature: :selinux
  defaultfor 'os.selinux.enabled' => true

  # only after saving in place (execute_changes), not after the dry run of need_to_run?
  def close_augeas
    if @aug && selinux_support? && @aug.get('/augeas/save') == SAVE_OVERWRITE
      root = resource[:root].sub(%r{/$}, '')
      @aug.match('/augeas/events/saved').map { |key| @aug.get(key).sub(%r{^/files}, root) }.uniq.each do |file|
        target = (File.symlink?(file) && File.exist?(file)) ? File.realpath(file) : file
        set_selinux_default_context(target)
      end
    end
  ensure
    super
  end
end
