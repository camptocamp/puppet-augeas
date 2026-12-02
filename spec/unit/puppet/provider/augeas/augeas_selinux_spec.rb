# frozen_string_literal: true

require 'spec_helper'

Dir.glob(File.expand_path('../../../../fixtures/modules/*/lib', __dir__)).each do |lib_dir|
  $LOAD_PATH.unshift(lib_dir) unless $LOAD_PATH.include?(lib_dir)
end

describe 'Puppet::Type.type(:augeas).provider(:augeas_selinux)' do
  let(:provider_class) { Puppet::Type.type(:augeas).provider(:augeas_selinux) }
  let(:resource_params) { { name: 'test', root: '/' } }
  let(:resource) { Puppet::Type.type(:augeas).new(resource_params) }
  let(:provider) { provider_class.new(resource) }
  let(:aug) { instance_double(Augeas, close: nil) }

  before do
    provider.aug = aug
    allow(provider).to receive(:selinux_support?).and_return(true)
    allow(provider).to receive(:set_selinux_default_context)
    allow(File).to receive(:symlink?).and_return(false)
  end

  describe 'provider metadata' do
    it 'inherits from the core augeas provider' do
      expect(provider_class.superclass).to eq(Puppet::Type.type(:augeas).provider(:augeas))
    end

    it 'matches defaultfor when os.selinux.enabled is true' do
      allow(Puppet.runtime[:facter]).to receive(:value).with('os.selinux.enabled').and_return(true)
      expect(provider_class.default_match).to eq('os.selinux.enabled' => true)
    end

    it 'does not match defaultfor when os.selinux.enabled is false' do
      allow(Puppet.runtime[:facter]).to receive(:value).with('os.selinux.enabled').and_return(false)
      expect(provider_class.default_match).to be_nil
    end
  end

  describe '#close_augeas' do
    context 'when saving in overwrite mode with SELinux enabled' do
      before do
        allow(aug).to receive(:get).with('/augeas/save').and_return('overwrite')
      end

      it 'restores default SELinux context once per unique saved file and closes augeas' do
        allow(aug).to receive(:match).with('/augeas/events/saved').and_return(
          ['/augeas/events/saved[1]', '/augeas/events/saved[2]', '/augeas/events/saved[3]'],
        )
        allow(aug).to receive(:get).with('/augeas/events/saved[1]').and_return('/files/etc/group')
        allow(aug).to receive(:get).with('/augeas/events/saved[2]').and_return('/files/etc/gshadow')
        allow(aug).to receive(:get).with('/augeas/events/saved[3]').and_return('/files/etc/group')

        provider.close_augeas

        expect(provider).to have_received(:set_selinux_default_context).with('/etc/group').once
        expect(provider).to have_received(:set_selinux_default_context).with('/etc/gshadow').once
        expect(aug).to have_received(:close)
        expect(provider.aug).to be_nil
      end

      context 'with a custom root containing a trailing slash' do
        let(:resource_params) { { name: 'test_root', root: '/mnt/sysroot/' } }

        it 'builds clean paths under root without duplicate slashes' do
          allow(aug).to receive(:match).with('/augeas/events/saved').and_return(['/augeas/events/saved[1]'])
          allow(aug).to receive(:get).with('/augeas/events/saved[1]').and_return('/files/etc/group')

          provider.close_augeas

          expect(provider).to have_received(:set_selinux_default_context).with('/mnt/sysroot/etc/group')
        end
      end

      context 'when a saved path is a symlink to another file' do
        it 'restores the SELinux context of the resolved target file' do
          allow(aug).to receive(:match).with('/augeas/events/saved').and_return(['/augeas/events/saved[1]'])
          allow(aug).to receive(:get).with('/augeas/events/saved[1]').and_return('/files/etc/sysconfig/selinux')
          allow(File).to receive(:symlink?).with('/etc/sysconfig/selinux').and_return(true)
          allow(File).to receive(:exist?).with('/etc/sysconfig/selinux').and_return(true)
          allow(File).to receive(:realpath).with('/etc/sysconfig/selinux').and_return('/etc/selinux/config')

          provider.close_augeas

          expect(provider).to have_received(:set_selinux_default_context).with('/etc/selinux/config')
        end
      end

      context 'when set_selinux_default_context raises an error' do
        it 'still closes the augeas handle in ensure' do
          allow(aug).to receive(:match).with('/augeas/events/saved').and_return(['/augeas/events/saved[1]'])
          allow(aug).to receive(:get).with('/augeas/events/saved[1]').and_return('/files/etc/group')
          allow(provider).to receive(:set_selinux_default_context).and_raise(Puppet::Error, 'boom')

          expect { provider.close_augeas }.to raise_error(Puppet::Error, 'boom')
          expect(aug).to have_received(:close)
          expect(provider.aug).to be_nil
        end
      end
    end

    context 'when closing after a newfile dry run' do
      it 'does not touch SELinux contexts and closes augeas' do
        allow(aug).to receive(:get).with('/augeas/save').and_return('newfile')

        provider.close_augeas

        expect(provider).not_to have_received(:set_selinux_default_context)
        expect(aug).to have_received(:close)
        expect(provider.aug).to be_nil
      end
    end

    context 'when SELinux is not supported at runtime' do
      it 'does not query augeas save events and closes augeas' do
        allow(provider).to receive(:selinux_support?).and_return(false)

        provider.close_augeas

        expect(provider).not_to have_received(:set_selinux_default_context)
        expect(aug).to have_received(:close)
      end
    end

    context 'when @aug is nil' do
      it 'returns cleanly without error' do
        provider.aug = nil
        expect { provider.close_augeas }.not_to raise_error
      end
    end
  end
end
