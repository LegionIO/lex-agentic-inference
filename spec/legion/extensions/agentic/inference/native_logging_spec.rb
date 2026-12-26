# frozen_string_literal: true

require 'tmpdir'
require 'legion/extensions/agentic/inference/prediction/client'

RSpec.describe Legion::Extensions::Agentic::Inference, 'native logging' do
  let(:owner) { { identity: 'private-owner', agent_id: 'private-agent' } }

  around do |example|
    Dir.mktmpdir do |dir|
      @log_file = File.join(dir, 'native.log')
      Legion::Logging.setup(level: 'debug', async: false, color: false, log_file: @log_file)
      example.run
    ensure
      Legion::Logging.setup(level: 'info', async: false, color: false, log_file: File::NULL)
    end
  end

  def log_output
    File.read(@log_file)
  end

  it 'links a completed prediction and one grade by full ID, then warns on a replay' do
    client = Legion::Extensions::Agentic::Inference::Prediction::Client.new(prediction_stores: {})
    result = client.predict(mode: :fault_localization, context: { note: 'private-context' },
                            description: 'private-description', **owner)
    id = result.fetch(:prediction_id)
    expect(client.resolve_prediction(prediction_id: id, outcome: :correct, **owner)).to include(resolved: true)
    expect(client.resolve_prediction(prediction_id: id, outcome: :incorrect, **owner)).to include(resolved: false)

    output = log_output
    tag = '[agentic][inference][prediction][client]'
    expect(output).to include("#{tag} DEBUG action=predict mode=fault_localization scoped=true estimated=true")
    expect(output).to include("#{tag} WARN action=resolve_prediction prediction_id=#{id} reason=already_resolved")
    completed = output.lines.grep(/#{Regexp.escape(tag)} INFO .*#{Regexp.escape(id)}/)
    expect(completed.size).to eq(2)
    expect(output).not_to include('private-')
  end

  it 'distinguishes missing authority, withheld evidence and an independently evaluated forecast' do
    episode = { id: 'private-episode', task: 'review', source: 'human', conversation: 'private-conversation',
                follow_up: 'rollback', predicted: 'rollback', **owner }
    expect(described_class.evaluate_forecasts(task: 'review', episodes: [episode], identity: owner[:identity]))
      .to include(error: :invalid_scope)
    expect(described_class.evaluate_forecasts(task: 'review', episodes: [], **owner)).to include(samples: 0)
    expect(described_class.evaluate_forecasts(task: 'review', episodes: [episode], **owner)).to include(samples: 1)

    output = log_output
    tag = '[agentic][inference]'
    expect(output).to include("#{tag} WARN action=evaluate_forecasts reason=invalid_scope")
    expect(output).to include("#{tag} DEBUG action=evaluate_forecasts status=insufficient_evidence abstained=0")
    expect(output).to include("#{tag} DEBUG action=select_forecasts supplied=1 eligible=1 independent=1")
    expect(output).to include("#{tag} INFO action=evaluate_forecasts evaluated=1 hits=1 paired=0")
    expect(output).not_to include('private-')
  end

  it 'applies the native severity threshold to belief admission and refusals' do
    Legion::Logging.setup(level: 'warn', async: false, color: false, log_file: @log_file)
    runner = Object.new.extend(Legion::Extensions::Agentic::Inference::BeliefRevision::Runners::BeliefRevision)
    expect(runner.add_belief(proposition: 'private-belief')).to include(success: true)
    expect(runner.revise_belief(belief_id: 'missing', new_credence: 0.3)).to include(success: false)

    output = log_output
    expect(output.lines.grep(/action=revise_belief/)).to contain_exactly(a_string_including(' WARN '))
    expect(output).not_to include('action=add_belief')
    expect(output).not_to include('private-')
  end
  it 'logs specific minimization refusals, terminal hypothesis evaluations and attractor counts' do
    free_energy = Legion::Extensions::Agentic::Inference::FreeEnergy::Client.new
    belief_id = free_energy.add_generative_belief(content: 'private-belief').fetch(:belief_id)
    expect(free_energy.minimize_free_energy(belief_id: belief_id)).to include(success: false)
    expect(free_energy.minimize_free_energy(belief_id: belief_id, mode: :unsupported)).to include(success: false)

    hypothesis = Legion::Extensions::Agentic::Inference::HypothesisTesting::Client.new
    hypothesis_id = hypothesis.propose_hypothesis(description: 'private-hypothesis', prior: 0.9).fetch(:hypothesis_id)
    expect(hypothesis.evaluate_hypothesis(hypothesis_id: hypothesis_id)).to include(status: :confirmed)

    gravity = Legion::Extensions::Agentic::Inference::Gravity::Client.new
    expect(gravity.cognitive_density_map).to include(success: true)

    output = log_output
    expect(output).to include('WARN action=minimize_perceptual reason=missing_observation')
    expect(output).to include('WARN action=minimize reason=unsupported_mode mode=unsupported')
    expect(output).to include('WARN action=minimize_free_energy reason=minimize_failed')
    expect(output).to include(" INFO [hypothesis_testing] evaluated #{hypothesis_id} status=confirmed")
    expect(output).to include('action=cognitive_density_map attractors=0')
    expect(output).not_to include('private-')
  end
end
