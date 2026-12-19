# frozen_string_literal: true

require 'legion/extensions/agentic/inference/forecast_evaluation'

RSpec.describe Legion::Extensions::Agentic::Inference, '.evaluate_forecasts' do
  def episode(number:, **overrides)
    { id: "e#{number}", task: 'release_review', conversation: "c#{number}", source: 'human',
      predicted: 'rollback', baseline: 'upgrade', follow_up: 'rollback', candidate: 'rollback',
      forecast_id: "f#{number}", at: number * 100, observed_at: (number * 100) + 1, evidence_ids: [] }.merge(overrides)
  end

  def evaluate(rows:, **)
    described_class.evaluate_forecasts(task: 'release_review', episodes: rows, **)
  end

  it 'keeps paired baseline comparisons separate from unpaired forecasts, shadow candidates and abstentions' do
    rows = [episode(number: 1), episode(number: 2, follow_up: 'upgrade'), episode(number: 3, predicted: 'upgrade', follow_up: 'upgrade'),
            episode(number: 4, predicted: nil), episode(number: 5, baseline: nil)]
    report = evaluate(rows: rows)
    expect(report).to include(status: :evaluated, samples: 5, hits: 3, misses: 1, evaluated: 4, abstained: 1,
                              coverage: 0.8, precision: 0.75, paired: 3, paired_hits: 2, baseline_hits: 2,
                              wins: 1, losses: 1, lift: 0.0)
    expect(report[:grades].map { |row| row[:comparison] }).to eq(%i[won lost tied unpaired unpaired])
    expect(report[:grades][3]).to include(conversation: 'c4', hit: nil, candidate_hit: true, baseline_hit: false)
    expect(evaluate(rows: rows.map { |row| row.merge(candidate: 'other') }).except(:grades)).to eq(report.except(:grades))
  end

  it 'never turns silence, unrelated observations or recycled evidence into credits' do
    rows = [episode(number: 1), episode(number: 2, source: 'assistant'), episode(number: 3, task: 'writing'), episode(number: 4, follow_up: nil),
            episode(number: 5, observed_at: 499), episode(number: 6, observed_at: 4201), episode(number: 7, id: 'e1'),
            episode(number: 8, forecast_id: 'f1'), episode(number: 9, conversation: 'c1'), episode(number: 10, evidence_ids: ['e10']),
            episode(number: 11, evidence_ids: ['e12']), episode(number: 12, evidence_ids: ['e1'], observed_at: 1200)]
    expect(evaluate(rows: rows)[:grades].map { |grade| grade[:id] }).to eq(%w[e1 e12])
  end

  it 'does not fabricate a baseline when restoring legacy rows' do
    row = episode(number: 1).slice(:id, :conversation, :task, :source, :predicted, :follow_up).transform_keys(&:to_s)
    report = evaluate(rows: [row])
    expect(report).to include(samples: 1, hits: 1, paired: 0, baseline_accuracy: nil, lift: nil)
    expect(report[:grades].first).to include(candidate: nil, candidate_hit: nil, baseline_hit: nil, forecast_id: nil)
  end

  it 'rejects ambiguous keys in restored episodes and accepts unknown keyword context' do
    ambiguous = episode(number: 1).merge('source' => 'assistant')
    expect(evaluate(rows: [ambiguous, episode(number: 2)], request_id: 'example')).to include(samples: 1, hits: 1)
  end

  it 'abstains on malformed or excessive histories and has no fabricated precision' do
    expect(evaluate(rows: [episode(number: 1, content: 'private')])).to include(samples: 0, coverage: nil)
    expect(evaluate(rows: Array.new(257) { |i| episode(number: i) })).to include(samples: 0, precision: nil)
    expect(evaluate(rows: [episode(number: 1, predicted: nil)])).to include(status: :insufficient_evidence, precision: nil,
                                                                            samples: 1, coverage: 0.0, abstained: 1)
  end

  it 'requires exact ownership if rows are not already pre-scoped and never mutates the caller' do
    rows = [episode(number: 1, agent_id: 'a', identity: 'user'), episode(number: 2, agent_id: 'b', identity: 'user'),
            episode(number: 3, agent_id: 'a', identity: 'User')]
    expect(evaluate(rows: rows)).to include(samples: 0)
    result = evaluate(rows: rows, agent_id: 'a', identity: 'user')
    expect(result).to include(samples: 1, hits: 1, lift: 1.0)
    result[:grades].first[:id].replace('different')
    expect(rows.first[:id]).to eq('e1')
  end
end
