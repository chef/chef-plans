# frozen_string_literal: true

require "stringio"

["hello", "", "\u00e9\u{1f600}", "a\"b\n"].each do |string|
  output = StringIO.new
  original_stdout = $stdout
  begin
    $stdout = output
    result = string.puts_v
  ensure
    $stdout = original_stdout
  end
  expected = {string: string, length: string.length}.inspect + "\n"
  raise "Unexpected output: #{output.string.inspect}" unless output.string == expected
  raise "Expected nil return" unless result.nil?
end

raise "Expected a C-defined method" unless String.instance_method(:puts_v).source_location.nil?
puts "native puts_v passed"
