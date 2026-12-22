# frozen_string_literal: true

require 'legion/extensions/agentic/inference/prediction/client'

RSpec.describe Legion::Extensions::Agentic::Inference::Prediction::Runners::Prediction do
  let(:client) { Legion::Extensions::Agentic::Inference::Prediction::Client.new(prediction_stores: {}) }

  it 'keeps registry access, scoring and unscoped trace publication off the public runner surface' do
    expect(described_class.public_instance_methods(false)).not_to include(:prediction_store, :estimate_confidence, :record_outcome_trace)
    expect(described_class).to respond_to(:predict, :prediction, :resolve_prediction)
    expect(client).not_to respond_to(:prediction_store, :estimate_confidence, :record_outcome_trace)
  end

  describe '#predict' do
    it 'uses the configured mode and context weights for new estimates while preserving explicit confidence' do
      policy = { mode_confidence: { fault_localization: 0.25 }, context_weight: 0.1, max_context_bonus: 0.15 }
      Legion::Settings.with_overlay(extensions: { agentic: { inference: { prediction: policy } } }) do
        expect(client.predict(mode: :fault_localization)[:confidence]).to eq(0.25)
        expect(client.predict(mode: :fault_localization, context: { a: 1 })[:confidence]).to eq(0.35)
        expect(client.predict(mode: :fault_localization, context: { a: 1, b: 2 })[:confidence]).to eq(0.4)
        expect(client.predict(mode: :functional_mapping)[:confidence]).to eq(0.6)
        expect(client.predict(mode: :fault_localization, confidence: 0.8)[:confidence]).to eq(0.8)
      end
      expect(client.predict(mode: :fault_localization)[:confidence]).to eq(0.7)
    end

    it 'captures the configured horizon at issue time and never reopens expired evidence on a longer policy' do
      issued = Time.now.utc
      allow(Time).to receive(:now).and_return(issued)
      short = { horizon_seconds: 10, confidence_min: 0.9 }
      first = Legion::Settings.with_overlay(extensions: { agentic: { inference: { prediction: short } } }) do
        client.predict(mode: :fault_localization, confidence: 0.7, horizon_seconds: 7200)
      end
      expect(first).to include(actionable: false)
      expect(client.predict(mode: :fault_localization, confidence: 0.7)).to include(actionable: true)
      allow(Time).to receive(:now).and_return(issued + 11)
      Legion::Settings.with_overlay(extensions: { agentic: { inference: { prediction: { horizon_seconds: 7200 } } } }) do
        expect(client.resolve_prediction(prediction_id: first[:prediction_id], outcome: :correct)).to include(resolved: false, reason: :expired)
        expect(client.pending_predictions[:count]).to eq(1)
        expect(client.prediction_accuracy).to include(total_outcomes: 0)
      end
    end

    it 'applies the configured accuracy and recent windows at the runner boundary' do
      %i[incorrect correct].each do |outcome|
        prediction = client.predict(mode: :boundary_testing, identity: 'reader')
        client.resolve_prediction(prediction_id: prediction[:prediction_id], identity: 'reader', outcome: outcome)
      end
      policy = { accuracy_window: 1, recent_limit: 1 }
      Legion::Settings.with_overlay(extensions: { agentic: { inference: { prediction: policy } } }) do
        prediction = client.predict(mode: :boundary_testing, identity: 'reader')
        expect(prediction[:rolling_accuracy]).to eq(1.0)
        expect(prediction[:resolved].map { |row| row[:outcome] }).to eq([:correct])
        expect(client.prediction_accuracy(identity: 'reader')).to eq(accuracy: 1.0, total_outcomes: 1)
      end
      expect(client.prediction_accuracy(identity: 'reader')).to eq(accuracy: 0.5, total_outcomes: 2)
    end

    it 'creates a prediction with valid mode' do
      result = client.predict(mode: :fault_localization, description: 'test')
      expect(result[:prediction_id]).to match(/\A[0-9a-f-]{36}\z/)
      expect(result[:mode]).to eq(:fault_localization)
    end

    it 'rejects invalid mode' do
      result = client.predict(mode: :invalid)
      expect(result[:error]).to eq(:invalid_mode)
    end

    it 'rejects malformed claim or confidence values without storing a guess' do
      [Float::NAN, 1.01, '0.5', true].each do |value|
        expect(client.predict(mode: :boundary_testing, confidence: value)).to include(error: :invalid_confidence)
      end
      expect(client.predict(mode: :boundary_testing, context: { prediction_claim: 'text' })).to include(error: :invalid_context)
      expect(client.pending_predictions[:count]).to eq(0)
    end

    it 'marks actionable predictions above confidence threshold' do
      result = client.predict(mode: :fault_localization, confidence: 0.9)
      expect(result[:actionable]).to be true
    end

    it 'marks non-actionable predictions below threshold' do
      result = client.predict(mode: :counterfactual, confidence: 0.3)
      expect(result[:actionable]).to be false
    end

    it 'estimates confidence based on mode' do
      fault = client.predict(mode: :fault_localization)
      counterfactual = client.predict(mode: :counterfactual)
      expect(fault[:confidence]).to be > counterfactual[:confidence]
    end
  end

  describe '#resolve_prediction' do
    it 'uses live weights only for the first unscoped outcome trace' do
      traces = []
      stub_const('Legion::Extensions::Agentic::Memory::Trace::Runners::Traces', Module.new do
        define_method(:store_trace) do |**trace|
          traces << trace
          { trace_id: 'example' }
        end
      end)
      id = client.predict(mode: :counterfactual)[:prediction_id]
      policy = { outcome_valence: { incorrect: -0.75 }, outcome_intensity: { incorrect: 0.4 } }
      Legion::Settings.with_overlay(extensions: { agentic: { inference: { prediction: policy } } }) do
        client.resolve_prediction(prediction_id: id, outcome: :incorrect)
      end
      expect(client.resolve_prediction(prediction_id: id, outcome: :correct)).to include(reason: :already_resolved)
      expect(traces).to contain_exactly(include(type: :episodic, emotional_valence: -0.75, emotional_intensity: 0.4, unresolved: true))
    end

    it 'reports an explicit trace rejection without logging the provider payload or losing an accepted grade' do
      stub_const('Legion::Extensions::Agentic::Memory::Trace::Runners::Traces', Module.new do
        def store_trace(**)
          { stored: false, success: false, reason: 'private payload' }
        end
      end)
      id = client.predict(mode: :functional_mapping)[:prediction_id]
      expect(client.log).to receive(:warn).with('[prediction] memory did not store the outcome trace')
      expect(client.log).not_to receive(:debug).with(/created/)
      expect(client.resolve_prediction(prediction_id: id, outcome: :correct)).to include(resolved: true)
      expect(client.prediction_accuracy).to eq(accuracy: 1.0, total_outcomes: 1)
    end

    it 'resolves a pending prediction' do
      pred = client.predict(mode: :functional_mapping)
      result = client.resolve_prediction(prediction_id: pred[:prediction_id], outcome: :correct)
      expect(result[:resolved]).to be true
    end

    it 'returns not_found for missing prediction' do
      result = client.resolve_prediction(prediction_id: 'nonexistent', outcome: :correct)
      expect(result[:resolved]).to be false
    end

    it 'reports an optional memory outage without recording its private message' do
      stub_const('Legion::Extensions::Agentic::Memory::Trace::Runners::Traces', Module.new do
        def store_trace(**)
          error = IOError.new('private payload')
          error.instance_variable_set(:@data, 'private record')
          error.set_backtrace(['private/location.rb:42'])
          raise error, cause: RuntimeError.new('private cause')
        end
      end)
      expect(client).to receive(:handle_exception).with(an_instance_of(IOError), level: :warn, operation: :prediction_outcome_trace) do |error|
        expect(error.message).not_to include('private payload')
        expect(error.cause).to be_nil
        expect(error.instance_variables).to be_empty
        expect(error.backtrace).not_to be_empty
        expect(error.backtrace).to all(start_with('prediction.rb:'))
      end
      id = client.predict(mode: :functional_mapping)[:prediction_id]
      expect(client.resolve_prediction(prediction_id: id, outcome: :correct)).to include(resolved: true)
    end

    it 'surfaces a programming error in the optional memory runner' do
      stub_const('Legion::Extensions::Agentic::Memory::Trace::Runners::Traces', Module.new do
        def store_trace(**)
          raise ArgumentError, 'invalid contract'
        end
      end)
      id = client.predict(mode: :functional_mapping)[:prediction_id]
      expect { client.resolve_prediction(prediction_id: id, outcome: :incorrect) }.to raise_error(ArgumentError, 'invalid contract')
    end

    it 'surfaces writes to frozen memory instead of reporting an outage' do
      stub_const('Legion::Extensions::Agentic::Memory::Trace::Runners::Traces', Module.new do
        def store_trace(**)
          raise FrozenError, 'frozen trace'
        end
      end)
      id = client.predict(mode: :functional_mapping)[:prediction_id]
      expect { client.resolve_prediction(prediction_id: id, outcome: :correct) }.to raise_error(FrozenError, 'frozen trace')
    end

    it 'counts a prediction outcome once and preserves the first resolution' do
      correct = client.predict(mode: :functional_mapping)
      incorrect = client.predict(mode: :functional_mapping)
      client.resolve_prediction(prediction_id: correct[:prediction_id], outcome: :correct, actual: 'observed')
      client.resolve_prediction(prediction_id: incorrect[:prediction_id], outcome: :incorrect)

      repeated = client.resolve_prediction(prediction_id: correct[:prediction_id], outcome: :correct)
      conflicting = client.resolve_prediction(prediction_id: correct[:prediction_id], outcome: :incorrect)

      expect(repeated).to include(resolved: false, reason: :already_resolved)
      expect(conflicting).to include(resolved: false, reason: :already_resolved)
      expect(client.prediction_accuracy).to eq(accuracy: 0.5, total_outcomes: 2)
      expect(client.get_prediction(prediction_id: correct[:prediction_id])[:prediction])
        .to include(status: :correct, actual: 'observed')
    end
  end

  describe '#pending_predictions' do
    it 'lists pending predictions' do
      client.predict(mode: :fault_localization)
      client.predict(mode: :boundary_testing)
      result = client.pending_predictions
      expect(result[:count]).to eq(2)
    end
  end

  describe '#expire_stale_predictions' do
    it 'returns zero expired when no pending predictions' do
      result = client.expire_stale_predictions
      expect(result[:expired_count]).to eq(0)
      expect(result[:remaining_pending]).to eq(0)
    end

    it 'expires predictions older than their horizon' do
      client.predict(mode: :fault_localization)
      client.predict(mode: :boundary_testing)

      allow(Time).to receive(:now).and_return(Time.now.utc + 3601)

      result = client.expire_stale_predictions
      expect(result[:expired_count]).to eq(2)
      expect(result[:remaining_pending]).to eq(0)
      expect(client.prediction_accuracy[:total_outcomes]).to eq(0)
      expect(client.expire_stale_predictions[:expired_count]).to eq(0)
    end

    it 'preserves predictions that have not exceeded their horizon' do
      client.predict(mode: :fault_localization)
      # created_at is just now, horizon is 3600s — not stale
      result = client.expire_stale_predictions
      expect(result[:expired_count]).to eq(0)
      expect(result[:remaining_pending]).to eq(1)
    end

    it 'only expires stale predictions when mixed with fresh ones' do
      client.predict(mode: :boundary_testing)
      allow(Time).to receive(:now).and_return(Time.now.utc + 3601)
      client.predict(mode: :fault_localization)

      result = client.expire_stale_predictions
      expect(result[:expired_count]).to eq(1)
      expect(result[:remaining_pending]).to eq(1)
    end
  end

  describe '#prediction_accuracy' do
    it 'computes accuracy' do
      3.times do
        pred = client.predict(mode: :fault_localization)
        client.resolve_prediction(prediction_id: pred[:prediction_id], outcome: :correct)
      end
      pred = client.predict(mode: :fault_localization)
      client.resolve_prediction(prediction_id: pred[:prediction_id], outcome: :incorrect)

      result = client.prediction_accuracy
      expect(result[:accuracy]).to eq(0.75)
    end
  end
end
