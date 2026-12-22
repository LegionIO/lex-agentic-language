# frozen_string_literal: true

source 'https://rubygems.org'

gemspec

# Pull request checks use the same sibling gems at pinned revisions.
companions = File.expand_path('.ci-dependencies', __dir__)

{
  'legion-data'         => '../../legion-data',
  'legion-llm'          => '../../legion-llm',
  'legion-mcp'          => '../../legion-mcp',
  'lex-llm'             => '../../extensions-ai/lex-llm',
  'lex-agentic-defense' => '../lex-agentic-defense',
  'lex-privatecore'     => '../../extensions/lex-privatecore'
}.each do |name, sibling|
  path = File.directory?(companions) ? File.join(companions, name) : File.expand_path(sibling, __dir__)
  gem name, path: path, require: false if File.directory?(path) && File.file?(File.join(path, "#{name}.gemspec"))
end

gem 'rubocop-legion'
