# frozen_string_literal: true

require 'legion/logging'
require 'legion/extensions/agentic/inference/settings'

module Legion
  module Extensions
    module Agentic
      module Inference
        # A caller supplies one relationship's completed, chronological episodes.
        # Predictions and the naive baseline are frozen at the opening turn.
        # Never reconstruct a missing forecast from what the person later said.
        module ForecastEvaluation
          include Legion::Logging::Helper

          FIELDS = %i[id conversation task source follow_up predicted baseline candidate
                      forecast_id at observed_at evidence_ids agent_id identity].freeze
          REFERENCE = /\A[a-zA-Z0-9][a-zA-Z0-9_.:-]{0,127}\z/
          LABEL = /\A[a-z][a-z0-9_]{0,63}\z/

          def evaluate_forecasts(task:, episodes:, agent_id: nil, identity: nil, **)
            config = settings
            validate_settings!(config: config, section: :forecast_evaluation)
            limits = config[:forecast_evaluation]
            scope = { agent_id: agent_id, identity: identity }.compact
            unless valid_scope?(scope)
              log.warn('action=evaluate_forecasts reason=invalid_scope')
              return summary([]).merge(status: :invalid_input, error: :invalid_scope)
            end

            unless episodes.is_a?(Array) && episodes.size <= limits[:max_episodes] && label?(task)
              log.warn('action=evaluate_forecasts reason=invalid_input')
              return summary([])
            end

            rows = episodes.filter_map { |input| observation(input, task.to_s, scope, limits[:horizon_seconds]) }
            grades = independent(rows).map { |row| grade(row) }
            log.debug { "action=select_forecasts supplied=#{episodes.size} eligible=#{rows.size} independent=#{grades.size}" }
            result = summary(grades)
            if result[:evaluated].positive?
              log.info { "action=evaluate_forecasts evaluated=#{result[:evaluated]} hits=#{result[:hits]} paired=#{result[:paired]}" }
            else
              log.debug { "action=evaluate_forecasts status=insufficient_evidence abstained=#{result[:abstained]}" }
            end
            result
          end

          private

          def valid_scope?(scope)
            scope.empty? || (scope.size == 2 && scope.values.all? { |key| key.is_a?(String) && !key.strip.empty? })
          end

          def normalize_episode(input)
            return unless input.is_a?(Hash) && input.size <= FIELDS.size

            # A restored legacy row may use strings. Reject mixed-key aliases.
            return unless input.keys.all? { |key| key.is_a?(Symbol) || (key.is_a?(String) && key.ascii_only? && key.bytesize <= 32) }

            row = input.transform_keys(&:to_sym)
            row if row.size == input.size && (row.keys - FIELDS).empty?
          end

          def observation(input, task, scope, horizon_seconds)
            row = normalize_episode(input)
            return unless row && row.slice(:agent_id, :identity) == scope
            return unless row[:source].to_s == 'human' && row[:task].to_s == task
            return unless reference?(row[:id]) && reference?(row[:conversation]) && label?(row[:follow_up])
            return unless row[:predicted].nil? || label?(row[:predicted])
            return unless valid_anchor?(row, horizon_seconds)

            row
          end

          def valid_anchor?(row, horizon_seconds)
            # Legacy rows predate prospective comparison. Keep only their
            # original grades, with no invented baseline or extra observations.
            return !row[:baseline] && !row[:candidate] unless row.keys.intersect?(%i[forecast_id at observed_at evidence_ids])
            return false unless reference?(row[:forecast_id]) && row[:forecast_id] != row[:id]
            return false unless row[:at].is_a?(Integer) && row[:observed_at].is_a?(Integer) && row[:at] >= 0
            return false unless (row[:observed_at] - row[:at]).between?(0, horizon_seconds)

            ids = row.fetch(:evidence_ids, [])
            ids.is_a?(Array) && ids.size <= 4 && ids.all? { |id| reference?(id) } &&
              ids.uniq.size == ids.size && !ids.intersect?([row[:id], row[:forecast_id]])
          end

          def independent(rows)
            positions = {}
            rows.each_with_index { |row, index| positions[row[:id]] ||= index }
            references = {}
            threads = {}
            rows.each_with_index.filter_map do |row, index|
              ids = row.values_at(:id, :forecast_id).compact
              next if threads.key?(row[:conversation]) || ids.any? { |id| references.key?(id) }
              next if Array(row[:evidence_ids]).any? do |id|
                position = positions[id]
                position && (position >= index || rows[position][:observed_at].to_i > row[:at])
              end

              ids.each { |id| references[id] = true }
              threads[row[:conversation]] = true
              row
            end
          end

          def grade(row)
            observed = row.fetch(:follow_up).to_s
            predicted = row[:predicted]&.to_s
            baseline = row[:baseline].to_s if label?(row[:baseline])
            candidate = row[:candidate].to_s if label?(row[:candidate])
            hit = predicted && predicted == observed
            other = baseline && baseline == observed
            {
              id: row[:id].dup, conversation: row[:conversation].dup, forecast_id: row[:forecast_id]&.dup, follow_up: observed.dup,
              predicted: predicted&.dup, hit: hit, baseline: baseline&.dup, baseline_hit: other,
              candidate: candidate&.dup, candidate_hit: candidate && candidate == observed,
              comparison: comparison(hit, other)
            }
          end

          def comparison(hit, baseline_hit)
            return :unpaired if hit.nil? || baseline_hit.nil?
            return :tied if hit == baseline_hit

            hit ? :won : :lost
          end

          def summary(grades)
            paired = grades.reject { |grade| grade[:comparison] == :unpaired }
            evaluated = grades.count { |grade| !grade[:hit].nil? }
            hits = grades.count { |grade| grade[:hit] }
            paired_hits = paired.count { |grade| grade[:hit] }
            baseline_hits = paired.count { |grade| grade[:baseline_hit] }
            {
              status: evaluated.positive? ? :evaluated : :insufficient_evidence,
              samples: grades.size, hits: hits, misses: evaluated - hits, abstained: grades.size - evaluated,
              evaluated: evaluated, coverage: ratio(evaluated, grades.size), precision: ratio(hits, evaluated),
              paired: paired.size, paired_hits: paired_hits, baseline_hits: baseline_hits,
              paired_accuracy: ratio(paired_hits, paired.size), baseline_accuracy: ratio(baseline_hits, paired.size),
              wins: paired.count { |grade| grade[:comparison] == :won },
              losses: paired.count { |grade| grade[:comparison] == :lost },
              lift: ratio(paired_hits - baseline_hits, paired.size), grades: grades
            }
          end

          def ratio(count, total)
            count.fdiv(total) if total.positive?
          end

          def reference?(value)
            value.is_a?(String) && value.ascii_only? && REFERENCE.match?(value)
          end

          def label?(value)
            (value.is_a?(String) || value.is_a?(Symbol)) && value.to_s.ascii_only? && LABEL.match?(value.to_s)
          end
        end

        extend Legion::Extensions::Agentic::Inference::ForecastEvaluation

        private_constant :ForecastEvaluation
      end
    end
  end
end
