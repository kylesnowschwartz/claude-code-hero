# frozen_string_literal: true

module Hero
  # Cleanup primitives for level definitions.
  # Included by Hero::Level alongside Hero::Checks, which provides the shared
  # expand and dig_keys helpers.
  module Cleanup
    def remove_file(path)
      full = expand(path)
      return unless File.exist?(full)

      File.delete(full) unless dry_run?
      record_action("remove #{path}")
    end

    def remove_dir_if_empty(path)
      full = expand(path)
      return unless File.directory?(full) && (Dir.entries(full) - %w[. ..]).empty?

      Dir.rmdir(full) unless dry_run?
      record_action("rmdir #{path}")
    end

    def remove_md_section(path, heading:)
      full = expand(path)
      return unless File.exist?(full)

      lines = File.readlines(full)
      start_idx = lines.index { |l| l.strip == heading }
      return unless start_idx

      end_idx = find_next_heading(lines, start_idx) || lines.size
      lines.slice!(start_idx...end_idx)
      lines.pop while lines.last&.strip&.empty?

      File.write(full, lines.join) unless dry_run?
      record_action("remove section '#{heading}' from #{path}")
    end

    def json_remove_matching(path, keys:, pattern:, cleanup_keys: [])
      full = expand(path)
      return unless File.exist?(full)

      data = JSON.parse(File.read(full))
      arr = dig_keys(data, keys)
      return unless arr.is_a?(Array)

      re = Regexp.new(pattern)
      before = arr.size
      arr.reject! { |entry| entry.to_s.match?(re) }
      return if arr.size == before

      prune_empty_containers(data, cleanup_keys)
      File.write(full, "#{JSON.pretty_generate(data)}\n") unless dry_run?
      record_action("remove matching entries from #{path}")
    end

    def reset_file_region(path, start_marker:, end_marker:, replacement:)
      full = expand(path)
      return unless File.exist?(full)

      lines = File.readlines(full)
      start_idx = lines.index { |l| l.include?(start_marker) }
      return unless start_idx

      end_idx = ((start_idx + 1)...lines.size).find { |i| lines[i].include?(end_marker) }
      return unless end_idx

      # Replace lines between markers (exclusive of markers themselves)
      lines[(start_idx + 1)...end_idx] = ["#{replacement}\n"]
      File.binwrite(full, lines.join) unless dry_run?
      record_action("reset region in #{path}")
    end

    def json_remove_from_arrays(path, removals:, cleanup_paths: [])
      full = expand(path)
      return unless File.exist?(full)

      data = JSON.parse(File.read(full))
      changed = apply_removals(data, removals)
      prune_empty_containers(data, cleanup_paths)

      return unless changed

      File.write(full, "#{JSON.pretty_generate(data)}\n") unless dry_run?
      record_action("remove hero entries from #{path}")
    end

    private

    def find_next_heading(lines, start_idx)
      ((start_idx + 1)...lines.size).find { |i| lines[i].strip.start_with?('## ') }
    end

    def apply_removals(data, removals)
      changed = false
      removals.each do |keys, values|
        arr = dig_keys(data, keys)
        next unless arr.is_a?(Array)

        before = arr.size
        values.each { |v| arr.delete(v) }
        changed = true if arr.size != before
      end
      changed
    end

    def prune_empty_containers(data, paths)
      paths.each do |keys|
        parent_keys = keys[0..-2]
        key = keys.last
        parent = parent_keys.empty? ? data : dig_keys(data, parent_keys)
        next unless parent.is_a?(Hash)

        val = parent[key]
        parent.delete(key) if (val.is_a?(Array) && val.empty?) || (val.is_a?(Hash) && val.empty?)
      end
    end

    def dry_run?
      @dry_run || false
    end

    def record_action(msg)
      @actions ||= []
      @actions << msg
    end
  end
end
