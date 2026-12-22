# frozen_string_literal: true

# The host base class is supplied by spec_helper in standalone gem tests.
$LOADED_FEATURES << 'legion/extensions/actors/every'

require 'legion/extensions/agentic/inference/prediction/actors/expire_predictions'

RSpec.describe Legion::Extensions::Agentic::Inference::Prediction::Actor::ExpirePredictions do
  subject(:actor) { described_class.new }

  describe '#runner_class' do
    it { expect(actor.runner_class).to eq Legion::Extensions::Agentic::Inference::Prediction::Runners::Prediction }
  end

  describe '#runner_function' do
    it { expect(actor.runner_function).to eq 'expire_stale_predictions' }
  end

  describe '#time' do
    it { expect(actor.time).to eq 300 }

    it 'selects the configured interval independently from the lifetime of a prediction' do
      Legion::Settings.with_overlay(extensions: { agentic: { inference: { prediction: { expiration_interval_seconds: 30 } } } }) do
        expect(actor.time).to eq(30)
        expect(Legion::Extensions::Agentic::Inference.settings[:prediction][:horizon_seconds]).to eq(3600)
      end
      expect(actor.time).to eq(300)
    end
  end

  describe '#run_now?' do
    it { expect(actor.run_now?).to be false }
  end

  describe '#use_runner?' do
    it { expect(actor.use_runner?).to be false }
  end

  describe '#check_subtask?' do
    it { expect(actor.check_subtask?).to be false }
  end

  describe '#generate_task?' do
    it { expect(actor.generate_task?).to be false }
  end
end
