require 'capistrano/scm/plugin'

class Capistrano::SCM
  class GitRsync < ::Capistrano::SCM::Plugin
    # Picks the release directory to move to the new release path, or nil to start from scratch.
    #
    # Never the one `current` points at: moving it leaves `current` dangling until
    # deploy:symlink:release, so the running app loses its files. A release newer than
    # `current` was left by a failed deploy and is not part of the rollback history, so it
    # goes first; otherwise the oldest release, which deploy:cleanup would remove anyway.
    def self.release_to_recycle(releases, current_release)
      candidates = releases.sort - [current_release]
      leftovers = current_release ? candidates.select { |release| release > current_release } : []
      leftovers.first || candidates.first
    end

    def set_defaults
      # command-line options for rsync
      # Without -t option (timestamp)
      set_if_empty :rsync_options, %w[--archive --human-readable --verbose --delete --exclude=.git*]
      set_if_empty :rsync_extra_options, []

      # Local cache (Git checkout will happen here, resulting files then get rsynced to the remote server)
      set_if_empty :git_checkout_to, "/usr/local/src/capistrano-rsync-deploy/#{fetch(:application)}/#{fetch(:stage)}"

      # shallow clone depth for git clone and fetch. This is to prevent the local cache from having too much history,
      # which can make git operations slow.
      set_if_empty :git_shallow_clone_depth, 1
    end

    def define_tasks
      namespace :git_rsync do
        desc <<-DESC
            Copy application source code from (remote) cache to release path.

        DESC
        task create_release: :update_local_cache do
          on release_roles :all do
            checkout_to = fetch(:git_checkout_to)

            releases = capture(:ls, releases_path).split
            current_release = (File.basename(capture(:readlink, current_path).strip) if test("[ -L #{current_path} ]"))

            # Start from an existing release directory rather than an empty one,
            # so rsync only has to copy what changed.
            recycled_release = Capistrano::SCM::GitRsync.release_to_recycle(releases, current_release)

            if recycled_release
              execute :mv, releases_path.join(recycled_release), release_path
            end

            # Without -t option (timestamp)
            rsync_opts = [*fetch(:rsync_options), *fetch(:rsync_extra_options)]
            execute :rsync, *rsync_opts, "#{checkout_to}/", "#{release_path}/"
          end
        end

        desc <<-DESC
            Update local cache of application source code.

            This will be checked out to :git_checkout_to.
        DESC
        task :update_local_cache do
          on release_roles :all do
            checkout_to = fetch(:git_checkout_to)
            branch = fetch(:branch)
            depth = fetch(:git_shallow_clone_depth).to_s

            unless test("[ -e #{checkout_to}/.git ]")
              execute :mkdir, '-p', checkout_to

              # Specify --depth when cloning
              execute :git, :clone, '--depth', depth, '--quiet', repo_url, checkout_to
            end

            within checkout_to do
              # If the remote branch tip is already checked out, skip fetching.
              # A shallow `git fetch --depth` for a tip the cache already has can
              # turn into a long negotiation (a dozen or more HTTP requests in a
              # burst), which AWS CodeCommit rejects with HTTP 429.
              remote_head = capture(:git, 'ls-remote', 'origin', "refs/heads/#{branch}",
                                    raise_on_non_zero_exit: false).split.first
              local_head = capture(:git, 'rev-parse', 'HEAD', raise_on_non_zero_exit: false).strip

              if remote_head && remote_head == local_head
                info "#{branch} is already at #{local_head} in #{checkout_to}; skipping git fetch."
                execute :git, :reset, '--hard', 'HEAD'
              else
                # Specify --depth when fetching to prevent history from becoming too deep
                execute :git, :fetch, '--depth', depth, '--quiet', 'origin', branch
                execute :git, :reset, '--hard', 'FETCH_HEAD'
              end
            end
          end
        end

        desc <<-DESC
            Determine version of code that rsync will deploy.

            By default, this is the latest version of the code on branch :branch.
        DESC
        task :set_current_revision do
          on release_roles(:all).first do
            checkout_to = fetch(:git_checkout_to)
            within checkout_to do
              set :current_revision, capture(:git, 'rev-parse', 'HEAD')
            end
          end
        end
      end
    end

    def register_hooks
      after  'deploy:new_release_path'    , 'git_rsync:create_release'
      before 'deploy:set_current_revision', 'git_rsync:set_current_revision'
    end
  end
end
