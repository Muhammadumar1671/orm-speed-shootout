# Ruby service — ActiveRecord + Sinatra + Puma

> ⚠️ Needs **Ruby 3.1+**. Your system Ruby is 2.6 (EOL). Install a modern Ruby so
> the comparison is fair (Ruby 3.3 has YJIT and is dramatically faster):
> ```bash
> brew install ruby
> echo 'export PATH="/opt/homebrew/opt/ruby/bin:$PATH"' >> ~/.zshrc
> exec zsh            # reload shell, then check: ruby -v  (should be 3.x)
> ```

```bash
cd services/ruby-ar
gem install bundler
bundle config set --local path vendor/bundle
bundle install

export DATABASE_URL="postgresql://umar@localhost:5432/orm_bench"
export POOL_SIZE=20
export RUBY_YJIT_ENABLE=1     # turn on the JIT for a fair number
export OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES  # REQUIRED on macOS: Puma cluster
                              # workers crash on fork() touching the ObjC runtime without this

# Benchmark config (Puma cluster: workers = cores, threads per worker):
bundle exec puma -w 8 -t 5:5 -p 8005 config.ru
```

- ORM: ActiveRecord 7.1. `includes` eager-loads the nested `/orders/:id`; a correlated
  subquery supplies `item_count`; `group`/`sum` for top-products.
- Driver: `pg` gem (libpq). Pool size = `POOL_SIZE`, passed via the DB URL.
- Ruby has a GIL: concurrency comes from Puma **workers** (processes). Enable YJIT.
