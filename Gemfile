# frozen_string_literal: true

source 'https://rubygems.org'

gemspec

# Pull request checks use the same sibling gems at pinned revisions.
companions = File.expand_path('.ci-dependencies', __dir__)

defense = File.directory?(companions) ? File.join(companions, 'lex-agentic-defense') : '../lex-agentic-defense'
privatecore = File.directory?(companions) ? File.join(companions, 'lex-privatecore') : '../../extensions/lex-privatecore'
gem 'lex-agentic-defense', path: defense if File.directory?(File.expand_path(defense, __dir__))
gem 'lex-privatecore', path: privatecore if File.directory?(File.expand_path(privatecore, __dir__))

gem 'rubocop-legion'
