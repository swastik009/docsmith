# frozen_string_literal: true

require "diff/lcs"
require "cgi"

module Docsmith
  module Diff
    module Renderers
      # Diffs by line, and does the grouping, offsets and HTML for every content
      # type. Subclasses only override #tokenize.
      #
      # An edit is a contiguous run of changes with both sides always present; a
      # pure insertion or deletion has a zero-width span on the other side.
      class Base
        # Diff::LCS actions that consume a token on each side.
        OLD_SIDE = %w[- !].freeze
        NEW_SIDE = %w[+ !].freeze

        # Lines without their newline, otherwise appending a line would mark the
        # previous one as changed.
        # @return [Array<Array(String, Integer)>] [token, start_offset] pairs
        def tokenize(content)
          offset = 0
          content.to_s.split("\n", -1).map do |line|
            token = [line, offset]
            offset += line.length + 1
            token
          end
        end

        # @return [Array<Hash>] edits, see Diff::Result#changes
        def compute(old_content, new_content)
          old_content = old_content.to_s
          new_content = new_content.to_s
          old_tokens  = tokenize(old_content)
          new_tokens  = tokenize(new_content)

          edits = []
          run   = []

          ::Diff::LCS.sdiff(old_tokens.map(&:first), new_tokens.map(&:first)).each do |hunk|
            if hunk.action == "="
              edits << build_edit(run, old_tokens, new_tokens, old_content, new_content) unless run.empty?
              run = []
            else
              run << hunk
            end
          end
          edits << build_edit(run, old_tokens, new_tokens, old_content, new_content) unless run.empty?

          edits
        end

        # Shows edits inside the unchanged text when both contents are given.
        # @return [String]
        def render_html(edits, old_content = nil, new_content = nil)
          body = if old_content && new_content
                   in_context(edits, old_content, new_content)
                 else
                   edits.map { |edit| markup(edit) }.join("\n")
                 end
          %(<div class="docsmith-diff">#{body}</div>)
        end

        private

        # Text between edits differs between the sides only in whitespace the
        # tokenizer skips. The longer side keeps the space around a deleted word.
        def in_context(edits, old_content, new_content)
          old_pos = new_pos = 0
          html = +""
          edits.each do |edit|
            html << unchanged(old_content[old_pos...edit[:old][:start]], new_content[new_pos...edit[:new][:start]])
            html << markup(edit)
            old_pos = edit[:old][:end]
            new_pos = edit[:new][:end]
          end
          html << unchanged(old_content[old_pos..], new_content[new_pos..])
        end

        def unchanged(old_text, new_text)
          CGI.escapeHTML([new_text, old_text].max_by(&:length))
        end

        def markup(edit)
          case edit[:type]
          when :insert  then insertion(edit[:new][:text])
          when :delete  then deletion(edit[:old][:text])
          when :replace then deletion(edit[:old][:text]) + insertion(edit[:new][:text])
          end
        end

        def insertion(text)
          %(<ins class="docsmith-addition">#{CGI.escapeHTML(text.to_s)}</ins>)
        end

        def deletion(text)
          %(<del class="docsmith-deletion">#{CGI.escapeHTML(text.to_s)}</del>)
        end

        def scan_with_offsets(content, pattern)
          matches = []
          content.to_s.scan(pattern) { matches << [::Regexp.last_match(0), ::Regexp.last_match.begin(0)] }
          matches
        end

        def build_edit(run, old_tokens, new_tokens, old_content, new_content)
          old_indexes = run.select { |h| OLD_SIDE.include?(h.action) }.map(&:old_position)
          new_indexes = run.select { |h| NEW_SIDE.include?(h.action) }.map(&:new_position)

          {
            type: edit_type(old_indexes, new_indexes),
            old:  span(old_content, old_tokens, old_indexes, run.first.old_position),
            new:  span(new_content, new_tokens, new_indexes, run.first.new_position)
          }
        end

        def edit_type(old_indexes, new_indexes)
          return :insert if old_indexes.empty?
          return :delete if new_indexes.empty?

          :replace
        end

        # Zero-width at fallback_index when this side has no tokens in the run.
        def span(content, tokens, indexes, fallback_index)
          if indexes.empty?
            start  = token_start(tokens, fallback_index, content)
            finish = start
          else
            last_text, last_start = tokens[indexes.last]
            start  = tokens[indexes.first][1]
            finish = last_start + last_text.length
          end

          line, column = line_and_column(content, start)
          { start: start, end: finish, line: line, column: column, text: content[start...finish].to_s }
        end

        def token_start(tokens, index, content)
          index < tokens.length ? tokens[index][1] : content.length
        end

        # 1-indexed line and column for a character offset.
        def line_and_column(content, offset)
          prefix       = content[0, offset].to_s
          last_newline = prefix.rindex("\n")

          [prefix.count("\n") + 1, last_newline.nil? ? offset + 1 : offset - last_newline]
        end
      end
    end
  end
end
