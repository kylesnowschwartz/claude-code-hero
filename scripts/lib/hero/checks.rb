# frozen_string_literal: true

module Hero
  class CheckFailed < StandardError; end

  # Verification primitives for level definitions.
  # Included by Hero::Level; methods execute in instance context.
  module Checks
    # Relative paths are project-root relative, not cwd relative -- the CLI runs
    # from wherever the player happens to be.
    def expand(path)
      return path.sub('~', Dir.home) if path.start_with?('~')
      return path if File.absolute_path?(path)

      File.join(Hero::PROJECT_ROOT, path)
    end

    # --- Verification primitives ---

    def file_exists(path)
      full = expand(path)
      raise CheckFailed, "Missing file: #{path}" unless File.file?(full)
    end

    def dir_exists(path)
      full = expand(path)
      raise CheckFailed, "Missing directory: #{path}" unless File.directory?(full)
    end

    def min_content_lines(path, min:)
      full = expand(path)
      count = File.readlines(full).count { |l| !l.strip.empty? }
      raise CheckFailed, "Expected >= #{min} non-blank lines in #{path}, found #{count}" unless count >= min
    end

    def heading_count(path, min:)
      full = expand(path)
      count = File.readlines(full).count { |l| l.match?(/^## /) }
      raise CheckFailed, "Expected >= #{min} ## headings in #{path}, found #{count}" unless count >= min
    end

    def grep_match(path, pattern, case_insensitive: false, expect_missing: false)
      full = expand(path)
      re = case_insensitive ? Regexp.new(pattern, Regexp::IGNORECASE) : Regexp.new(pattern)
      found = File.readlines(full).any? { |l| l.match?(re) }

      if expect_missing
        raise CheckFailed, "Pattern /#{pattern}/ should not be in #{path}" if found
      else
        raise CheckFailed, "Pattern /#{pattern}/ not found in #{path}" unless found
      end
    end

    def section_content_lines(path, heading:, min:)
      full = expand(path)
      lines = File.readlines(full)
      count = count_section_lines(lines, heading)

      return if count >= min

      raise CheckFailed, "Section '#{heading}' has #{count} content lines, expected >= #{min}"
    end

    def json_array_match(path, keys, pattern:)
      full = expand(path)
      data = JSON.parse(File.read(full))
      arr = dig_keys(data, keys)
      raise CheckFailed, "Key path #{keys.join('.')} not found in #{path}" unless arr.is_a?(Array)

      re = Regexp.new(pattern)
      return if arr.any? { |v| v.to_s.match?(re) }

      raise CheckFailed, "No element matching /#{pattern}/ in #{keys.join('.')} of #{path}"
    end

    # A hook event array holds matcher groups; the hook definitions nest in each
    # group's 'hooks' array. A flat array of hook objects is rejected by the
    # settings schema, so the shape is checked before the pattern.
    def json_hook_entry_match(path, event_keys, pattern:)
      full = expand(path)
      data = JSON.parse(File.read(full))
      groups = dig_keys(data, event_keys)
      event = event_keys.join('.')
      raise CheckFailed, "Key path #{event} not found in #{path}" unless groups.is_a?(Array)

      require_matcher_groups(groups, event, path)

      re = Regexp.new(pattern)
      return if groups.flat_map { |g| g['hooks'] }.any? { |entry| entry.to_s.match?(re) }

      raise CheckFailed, "No hook matching /#{pattern}/ nested under #{event} in #{path}"
    end

    def json_field_exists(path, keys)
      full = expand(path)
      data = JSON.parse(File.read(full))
      val = dig_keys(data, keys)
      return unless val.nil? || (val.respond_to?(:empty?) && val.empty?)

      raise CheckFailed, "Key path #{keys.join('.')} missing or empty in #{path}"
    end

    def find_file(name:, under:, path_contains: nil)
      full = expand(under)
      found = Dir.glob(File.join(full, '**', name))
      found = found.select { |f| f.include?(path_contains) } if path_contains
      raise CheckFailed, "File '#{name}' not found under #{under}" if found.empty?

      found.first
    end

    private

    def require_matcher_groups(groups, event, path)
      flat = groups.reject { |g| g.is_a?(Hash) && g['hooks'].is_a?(Array) }
      return if flat.empty?

      raise CheckFailed,
            "#{event} in #{path} must hold matcher groups, each with a nested 'hooks' array. " \
            "Found an entry with no 'hooks' array: #{flat.first.to_s[0, 120]}"
    end

    def count_section_lines(lines, heading)
      in_section = false
      count = 0

      lines.each do |line|
        if line.strip.start_with?('## ')
          break if in_section

          if line.strip == heading
            in_section = true
            next
          end
        elsif in_section && !line.strip.empty?
          count += 1
        end
      end

      raise CheckFailed, "Section '#{heading}' not found" unless in_section

      count
    end

    def dig_keys(data, keys)
      keys.reduce(data) { |d, k| d.is_a?(Hash) ? d[k] : nil }
    end
  end
end
