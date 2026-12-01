require 'yaml'

module Pod
  module Downloader
    # Redirects git downloads of selected repositories to local bare mirrors.
    #
    # `:branch` dependencies are resolved to a commit and then cloned with full
    # history, which is very slow for large repositories. When a repository is
    # listed in `~/.cocoapods/git_mirrors.yml`, its mirror is updated once per
    # process with an incremental `git fetch`, and git is told (through the
    # `GIT_CONFIG_*` environment variables, so only for this process and its
    # children) to use the mirror path instead of the remote URL. A plain path
    # makes git perform a local clone that hard-links objects.
    #
    # The Podfile and the lockfile are unaffected: they keep the original URL
    # and the resolved commit.
    #
    # Config format (keys are the exact URLs used in the Podfile):
    #
    #   git@git.example.com:ios/Foo.git: ~/git-mirrors/Foo.git
    #
    # When the file is missing nothing changes. When a mirror is missing or its
    # fetch fails, a warning is printed and the original URL is used.
    #
    module GitMirrors
      class << self
        # @return [Pathname] the mirror configuration file.
        #
        def config_path
          Pathname.new(ENV['CP_GIT_MIRRORS_CONFIG'] || (Config.instance.home_dir + 'git_mirrors.yml')).expand_path
        end

        # Prepares the mirror for the git URL in `params`, if one is configured.
        #
        # @param  [Hash] params the download params of a request.
        #
        # @return [Boolean] whether the URL is redirected to a mirror.
        #
        def prepare(params)
          url = params && params[:git]
          return false unless url
          url = url.to_s
          return state[url] if state.key?(url)

          mirror = mirrors[url]
          state[url] = mirror ? activate(url, mirror) : false
        end

        # Clears the memoized configuration and state. Does not touch `ENV`.
        #
        def reset!
          @mirrors = nil
          @state = nil
        end

        private

        def state
          @state ||= {}
        end

        def mirrors
          @mirrors ||= load_mirrors
        end

        def load_mirrors
          path = config_path
          return {} unless path.file?
          data = YAML.safe_load(path.read) || {}
          unless data.is_a?(Hash)
            UI.warn "[git mirrors] Ignoring `#{path}`: expected a mapping of URL to mirror path."
            return {}
          end
          data.each_with_object({}) do |(url, mirror), result|
            next if url.nil? || mirror.nil?
            result[url.to_s] = Pathname.new(mirror.to_s).expand_path
          end
        rescue ::StandardError => e
          UI.warn "[git mirrors] Ignoring `#{path}`: #{e.message}"
          {}
        end

        def activate(url, mirror)
          unless mirror.directory?
            UI.warn "[git mirrors] Mirror `#{mirror}` for `#{url}` does not exist, using the remote."
            return false
          end

          ok = UI.section("Updating git mirror `#{mirror}`", '-> ') do
            fetch(mirror)
          end
          unless ok
            UI.warn "[git mirrors] Failed to fetch `#{mirror}`, using the remote `#{url}`."
            return false
          end

          add_git_config("url.#{mirror}.insteadOf", url)
          true
        end

        def fetch(mirror)
          Executable.execute_command('git', ['-C', mirror.to_s, 'fetch', '--prune', '--quiet'], true)
          true
        rescue ::StandardError => e
          UI.message e.message
          false
        end

        def add_git_config(key, value)
          index = ENV['GIT_CONFIG_COUNT'].to_i
          ENV["GIT_CONFIG_KEY_#{index}"] = key
          ENV["GIT_CONFIG_VALUE_#{index}"] = value
          ENV['GIT_CONFIG_COUNT'] = (index + 1).to_s
        end
      end
    end
  end
end
