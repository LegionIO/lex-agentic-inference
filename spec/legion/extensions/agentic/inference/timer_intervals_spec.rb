# frozen_string_literal: true

$LOADED_FEATURES << 'legion/extensions/actors/every'

require 'legion/extensions/agentic/inference/abductive/actors/update_abductive_reasoning'
require 'legion/extensions/agentic/inference/affordance/actors/scan'
require 'legion/extensions/agentic/inference/belief_revision/actors/update_belief_revision'
require 'legion/extensions/agentic/inference/coherence/actors/update_cognitive_coherence'
require 'legion/extensions/agentic/inference/expectation_violation/actors/decay_violations'
require 'legion/extensions/agentic/inference/free_energy/actors/update_free_energy'
require 'legion/extensions/agentic/inference/horizon/actors/adjust'
require 'legion/extensions/agentic/inference/momentum/actors/update_cognitive_momentum'
require 'legion/extensions/agentic/inference/predictive_coding/actors/decay'
require 'legion/extensions/agentic/inference/reality_testing/actors/decay_beliefs'

RSpec.describe Legion::Extensions::Agentic::Inference do
  it 'schedules expectation cleanup independently of an invalid retention threshold' do
    actor = Legion::Extensions::Agentic::Inference::ExpectationViolation::Actor::DecayViolations.allocate
    policy = { decay_interval_seconds: 17, threshold_seconds: 0 }
    Legion::Settings.with_overlay(extensions: { agentic: { inference: { expectation_violation: policy } } }) do
      expect(actor.time).to eq(17)
      expect { described_class.validate_settings!(config: described_class.settings, section: :expectation_violation) }
        .to raise_error(ArgumentError, /threshold_seconds/)
    end
    expect(actor.time).to eq(300)
  end

  it 'rejects unrecognized sections even if they contain a valid timer value' do
    config = { unknown: { update_interval_seconds: 42 } }
    expect { described_class.validate_settings!(config: config, section: :unknown) }.to raise_error(ArgumentError, /unknown inference section/)
  end

  [
    [Legion::Extensions::Agentic::Inference::Abductive::Actor::UpdateAbductiveReasoning, :abductive, :update_interval_seconds, 60],
    [Legion::Extensions::Agentic::Inference::Affordance::Actor::Scan, :affordance, :scan_interval_seconds, 30],
    [Legion::Extensions::Agentic::Inference::BeliefRevision::Actor::UpdateBeliefRevision, :belief_revision, :update_interval_seconds, 120],
    [Legion::Extensions::Agentic::Inference::Coherence::Actor::UpdateCognitiveCoherence, :coherence, :update_interval_seconds, 120],
    [Legion::Extensions::Agentic::Inference::ExpectationViolation::Actor::DecayViolations, :expectation_violation, :decay_interval_seconds, 300],
    [Legion::Extensions::Agentic::Inference::FreeEnergy::Actor::UpdateFreeEnergy, :free_energy, :update_interval_seconds, 30],
    [Legion::Extensions::Agentic::Inference::Horizon::Actor::Adjust, :horizon, :adjust_interval_seconds, 60],
    [Legion::Extensions::Agentic::Inference::Momentum::Actor::UpdateCognitiveMomentum, :momentum, :update_interval_seconds, 60],
    [Legion::Extensions::Agentic::Inference::PredictiveCoding::Actor::Decay, :predictive_coding, :decay_interval_seconds, 60],
    [Legion::Extensions::Agentic::Inference::RealityTesting::Actor::DecayBeliefs, :reality_testing, :decay_interval_seconds, 300]
  ].each do |timer, section, key, default|
    describe "#{section}.#{key}" do
      subject(:actor) { timer.allocate }

      it 'uses the configured interval without changing the default or dispatch policy' do
        expect(actor.time).to eq(default)
        policy = { section => { key => 17 } }
        Legion::Settings.with_overlay(extensions: { agentic: { inference: policy } }) do
          expect(actor.time).to eq(17)
          expect(actor.use_runner?).to be(false)
          expect(actor.runner_class.public_method_defined?(actor.runner_function)).to be(true)
        end
        expect(actor.time).to eq(default)
      end

      it 'rejects invalid intervals before starting the timer' do
        [nil, false, '17', 0, -1, 0.25, Float::INFINITY, Float::NAN].each do |value|
          policy = { section => { key => value } }
          Legion::Settings.with_overlay(extensions: { agentic: { inference: policy } }) do
            expect { actor.time }.to raise_error(ArgumentError, /#{key}/)
          end
        end
      end

      it 'rejects a malformed settings section' do
        Legion::Settings.with_overlay(extensions: { agentic: { inference: { section => false } } }) do
          expect { actor.time }.to raise_error(ArgumentError, /#{section}/)
        end
      end
    end
  end
end
