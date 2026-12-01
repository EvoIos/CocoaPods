require File.expand_path('../../../spec_helper', __FILE__)

module Pod
  GIT_MIRRORS_SPEC_URL = 'git@example.invalid:ios/Foo.git'.freeze

  describe Downloader::GitMirrors do
    def git(*args)
      out = `git #{args.map { |a| Shellwords.escape(a.to_s) }.join(' ')} 2>&1`
      raise out unless $?.success?
      out
    end

    before do
      require 'shellwords'
      @saved_env = ENV.to_h.select { |k, _| k.start_with?('GIT_CONFIG_') || k == 'CP_GIT_MIRRORS_CONFIG' }
      ENV.keys.select { |k| k.start_with?('GIT_CONFIG_') }.each { |k| ENV.delete(k) }

      @tmp = Pathname.new(Dir.mktmpdir)
      @src = @tmp + 'src'
      git 'init', '-q', '-b', 'dev', @src
      git '-C', @src, '-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-q', '--allow-empty', '-m', 'one'
      @mirror = @tmp + 'Foo.git'
      git 'clone', '-q', '--mirror', @src, @mirror

      @config = @tmp + 'git_mirrors.yml'
      ENV['CP_GIT_MIRRORS_CONFIG'] = @config.to_s
      Downloader::GitMirrors.reset!
    end

    after do
      ENV.keys.select { |k| k.start_with?('GIT_CONFIG_') }.each { |k| ENV.delete(k) }
      ENV.delete('CP_GIT_MIRRORS_CONFIG')
      @saved_env.each { |k, v| ENV[k] = v }
      Downloader::GitMirrors.reset!
      @tmp.rmtree if @tmp.directory?
    end

    it 'does nothing without a config file' do
      Downloader::GitMirrors.prepare(:git => GIT_MIRRORS_SPEC_URL).should.be.false
      ENV['GIT_CONFIG_COUNT'].should.be.nil
    end

    it 'does nothing for params without a git GIT_MIRRORS_SPEC_URL' do
      @config.write({ GIT_MIRRORS_SPEC_URL => @mirror.to_s }.to_yaml)
      Downloader::GitMirrors.prepare(:http => 'https://example.com/a.zip').should.be.false
      Downloader::GitMirrors.prepare(nil).should.be.false
    end

    it 'does nothing for URLs that are not configured' do
      @config.write({ GIT_MIRRORS_SPEC_URL => @mirror.to_s }.to_yaml)
      Downloader::GitMirrors.prepare(:git => 'git@example.invalid:ios/Other.git').should.be.false
      ENV['GIT_CONFIG_COUNT'].should.be.nil
    end

    it 'fetches the mirror and redirects git to it' do
      @config.write({ GIT_MIRRORS_SPEC_URL => @mirror.to_s }.to_yaml)
      git '-C', @src, '-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-q', '--allow-empty', '-m', 'two'
      head = git('-C', @src, 'rev-parse', 'HEAD').strip

      Downloader::GitMirrors.prepare(:git => GIT_MIRRORS_SPEC_URL, :branch => 'dev').should.be.true

      ENV['GIT_CONFIG_COUNT'].should == '1'
      ENV['GIT_CONFIG_KEY_0'].should == "url.#{@mirror}.insteadOf"
      ENV['GIT_CONFIG_VALUE_0'].should == GIT_MIRRORS_SPEC_URL
      git('ls-remote', '--', GIT_MIRRORS_SPEC_URL, 'dev').should.include "#{head}\trefs/heads/dev"
    end

    it 'lets the downloader resolve and clone a branch through the mirror' do
      @config.write({ GIT_MIRRORS_SPEC_URL => @mirror.to_s }.to_yaml)
      head = git('-C', @src, 'rev-parse', 'HEAD').strip
      Downloader::GitMirrors.prepare(:git => GIT_MIRRORS_SPEC_URL, :branch => 'dev')

      options = Downloader.preprocess_options(:git => GIT_MIRRORS_SPEC_URL, :branch => 'dev')
      options[:commit].should == head

      target = @tmp + 'out'
      Downloader.for_target(target, options).download
      git('-C', target, 'rev-parse', 'HEAD').strip.should == head
    end

    it 'prepares each GIT_MIRRORS_SPEC_URL only once per process' do
      @config.write({ GIT_MIRRORS_SPEC_URL => @mirror.to_s }.to_yaml)
      Downloader::GitMirrors.expects(:fetch).once.returns(true)
      Downloader::GitMirrors.prepare(:git => GIT_MIRRORS_SPEC_URL).should.be.true
      Downloader::GitMirrors.prepare(:git => GIT_MIRRORS_SPEC_URL).should.be.true
      ENV['GIT_CONFIG_COUNT'].should == '1'
    end

    it 'appends to existing GIT_CONFIG entries' do
      ENV['GIT_CONFIG_COUNT'] = '1'
      ENV['GIT_CONFIG_KEY_0'] = 'core.foo'
      ENV['GIT_CONFIG_VALUE_0'] = 'bar'
      @config.write({ GIT_MIRRORS_SPEC_URL => @mirror.to_s }.to_yaml)
      Downloader::GitMirrors.prepare(:git => GIT_MIRRORS_SPEC_URL).should.be.true
      ENV['GIT_CONFIG_COUNT'].should == '2'
      ENV['GIT_CONFIG_KEY_0'].should == 'core.foo'
      ENV['GIT_CONFIG_KEY_1'].should == "url.#{@mirror}.insteadOf"
    end

    it 'falls back to the remote when the mirror does not exist' do
      @config.write({ GIT_MIRRORS_SPEC_URL => (@tmp + 'missing.git').to_s }.to_yaml)
      Downloader::GitMirrors.prepare(:git => GIT_MIRRORS_SPEC_URL).should.be.false
      ENV['GIT_CONFIG_COUNT'].should.be.nil
      UI.warnings.should.include 'does not exist'
    end

    it 'falls back to the remote when fetching the mirror fails' do
      @config.write({ GIT_MIRRORS_SPEC_URL => @mirror.to_s }.to_yaml)
      git '-C', @mirror, 'remote', 'set-url', 'origin', (@tmp + 'gone').to_s
      Downloader::GitMirrors.prepare(:git => GIT_MIRRORS_SPEC_URL).should.be.false
      ENV['GIT_CONFIG_COUNT'].should.be.nil
      UI.warnings.should.include 'Failed to fetch'
    end

    it 'ignores a malformed config file' do
      @config.write("- just\n- a list\n")
      Downloader::GitMirrors.prepare(:git => GIT_MIRRORS_SPEC_URL).should.be.false
      UI.warnings.should.include 'expected a mapping'
    end
  end
end
