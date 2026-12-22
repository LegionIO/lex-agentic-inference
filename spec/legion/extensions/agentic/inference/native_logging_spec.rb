# frozen_string_literal: true

require 'legion/extensions/agentic/inference/prediction/client'

RSpec.describe Legion::Extensions::Agentic::Inference, 'native logging' do
  let(:events) { [] }
  let(:logger) { Legion::Logging::TaggedLogger.new(segments: {}, level: :debug) }
  let(:owner) { { identity: 'private-owner', agent_id: 'private-agent' } }

  before do
    allow(Legion::Logging).to receive(:emit_tagged) { |level, message, **| events << [level, message] }
  end

  it 'links a completed prediction and one grade by full ID, then warns on a replay' do
    client = described_class::Prediction::Client.new(prediction_stores: {})
    allow(client).to receive(:log).and_return(logger)
    result = client.predict(mode: :fault_localization, context: { note: 'private-context' }, description: 'private-description', **owner)
    id = result.fetch(:prediction_id)
    expect(client.resolve_prediction(prediction_id: id, outcome: :correct, **owner)).to include(resolved: true)
    expect(client.resolve_prediction(prediction_id: id, outcome: :incorrect, **owner)).to include(resolved: false)
    expect(events).to include([:debug, 'action=predict mode=fault_localization scoped=true estimated=true'],
                              [:warn, "action=resolve_prediction prediction_id=#{id} reason=already_resolved"])
    completed = events.filter_map { |level, message| message if level == :info }
    expect(completed.size).to eq(2)
    expect(completed).to all(include(id))
    expect(events.join).not_to include('private-')
  end

  it 'distinguishes missing authority, withheld evidence and an independently evaluated forecast' do
    allow(described_class).to receive(:log).and_return(logger)
    episode = { id: 'private-episode', task: 'review', source: 'human', conversation: 'private-conversation',
                follow_up: 'rollback', predicted: 'rollback', **owner }
    expect(described_class.evaluate_forecasts(task: 'review', episodes: [episode], identity: owner[:identity]))
      .to include(error: :invalid_scope)
    expect(described_class.evaluate_forecasts(task: 'review', episodes: [], **owner)).to include(samples: 0)
    expect(described_class.evaluate_forecasts(task: 'review', episodes: [episode], **owner)).to include(samples: 1)
    expect(events).to include(
      [:warn, 'action=evaluate_forecasts reason=invalid_scope'],
      [:debug, 'action=evaluate_forecasts status=insufficient_evidence abstained=0'],
      [:debug, 'action=select_forecasts supplied=1 eligible=1 independent=1'],
      [:info, 'action=evaluate_forecasts evaluated=1 hits=1 paired=0']
    )
    expect(events.join).not_to include('private-')
  end

  it 'applies the native severity threshold to belief admission and refusals' do
    runner = Object.new.extend(described_class::BeliefRevision::Runners::BeliefRevision)
    allow(runner).to receive(:log).and_return(Legion::Logging::TaggedLogger.new(segments: {}, level: :warn))
    expect(runner.add_belief(proposition: 'private-belief')).to include(success: true)
    expect(runner.revise_belief(belief_id: 'missing', new_credence: 0.3)).to include(success: false)
    expect(events).to contain_exactly([:warn, a_string_including('action=revise_belief')])
  end
end
