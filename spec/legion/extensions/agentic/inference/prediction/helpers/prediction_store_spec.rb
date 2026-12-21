# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Legion::Extensions::Agentic::Inference::Prediction::Helpers::PredictionStore do
  subject(:store) { described_class.new }

  let(:basic_prediction) do
    {
      mode:        :fault_localization,
      confidence:  0.75,
      description: 'disk latency spike incoming',
      status:      :pending
    }
  end

  describe '#initialize' do
    it 'starts with empty predictions hash' do
      expect(store.predictions).to eq({})
    end

    it 'starts with empty outcomes array' do
      expect(store.outcomes).to eq([])
    end
  end

  describe '#write_prediction' do
    it 'shrinks to the new capacity on write without losing or reassigning a retained grade' do
      id = store.write_prediction(prediction: basic_prediction.merge(domain: :review))
      store.resolve(prediction_id: id, outcome: :correct)
      3.times { store.write_prediction(prediction: basic_prediction.dup) }
      Legion::Settings.with_overlay(extensions: { agentic: { inference: { prediction: { max_predictions: 1 } } } }) do
        latest = store.write_prediction(prediction: basic_prediction.dup)
        expect(store.predictions.keys).to eq([latest])
        store.write_prediction(prediction: basic_prediction.merge(prediction_id: id, domain: :planning, confidence: 0.1))
        expect(store.resolve(prediction_id: id, outcome: :incorrect)).to be_nil
        expect(store.statistics).to eq(accuracy: 1.0, total_outcomes: 1)
        expect(store.recently_resolved(domain: :review)).to contain_exactly(
          include(prediction_id: id, outcome_domain: :review, confidence: 0.75, outcome: :correct)
        )
      end
    end

    it 'returns a UUID string' do
      id = store.write_prediction(prediction: basic_prediction.dup)
      expect(id).to match(/\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/)
    end

    it 'stores the prediction under the returned id' do
      id = store.write_prediction(prediction: basic_prediction.dup)
      expect(store.predictions[id]).not_to be_nil
    end

    it 'sets prediction_id on the prediction hash' do
      prediction = basic_prediction.dup
      id = store.write_prediction(prediction: prediction)
      expect(prediction[:prediction_id]).to eq(id)
    end

    it 'preserves a caller-supplied prediction_id' do
      prediction = basic_prediction.merge(prediction_id: 'my-custom-id')
      returned_id = store.write_prediction(prediction: prediction)
      expect(returned_id).to eq('my-custom-id')
      expect(store.predictions['my-custom-id']).not_to be_nil
    end

    it 'sets created_at when not supplied' do
      prediction = basic_prediction.dup
      before = Time.now.utc
      store.write_prediction(prediction: prediction)
      expect(prediction[:created_at]).to be >= before
    end

    it 'preserves a caller-supplied created_at' do
      custom_time = Time.now.utc - 3600
      prediction  = basic_prediction.merge(created_at: custom_time)
      store.write_prediction(prediction: prediction)
      expect(prediction[:created_at]).to eq(custom_time)
    end

    it 'sets default status to :pending' do
      prediction = { mode: :counterfactual, confidence: 0.5 }
      store.write_prediction(prediction: prediction)
      expect(prediction[:status]).to eq(:pending)
    end

    it 'preserves a caller-supplied status' do
      prediction = basic_prediction.merge(status: :expired)
      store.write_prediction(prediction: prediction)
      expect(prediction[:status]).to eq(:expired)
    end

    it 'increments count with each stored prediction' do
      3.times { store.write_prediction(prediction: basic_prediction.dup) }
      expect(store.count).to eq(3)
    end
  end

  describe '#prediction' do
    it 'retrieves a stored prediction by id' do
      id = store.write_prediction(prediction: basic_prediction.dup)
      result = store.prediction(prediction_id: id)
      expect(result[:mode]).to eq(:fault_localization)
    end

    it 'returns nil for an unknown id' do
      expect(store.prediction(prediction_id: 'no-such-id')).to be_nil
    end
  end

  describe '#resolve' do
    let!(:prediction_id) { store.write_prediction(prediction: basic_prediction.dup) }

    it 'returns the updated prediction' do
      result = store.resolve(prediction_id: prediction_id, outcome: :correct)
      expect(result).to be_a(Hash)
      expect(result[:prediction_id]).to eq(prediction_id)
    end

    it 'accepts just one winner under concurrent, conflicting resolution' do
      workers = %i[correct incorrect].map do |outcome|
        Thread.new { store.resolve(prediction_id: prediction_id, outcome: outcome) }
      end
      winners = workers.filter_map(&:value)
      expect(winners.size).to eq(1)
      expect(store.outcomes.map { |row| row[:outcome] }).to eq([winners.first[:status]])
      expect(store.prediction(prediction_id: prediction_id)[:status]).to eq(winners.first[:status])
    end

    it 'prevents repeated writes or mutations of returned evidence from replaying an already graded ID' do
      store.resolve(prediction_id: prediction_id, outcome: :correct)
      store.write_prediction(prediction: basic_prediction.merge(prediction_id: prediction_id))
      store.predictions[prediction_id][:status] = :pending
      store.outcomes.first[:outcome] = :incorrect
      expect(store.resolve(prediction_id: prediction_id, outcome: :incorrect)).to be_nil
      expect(store.accuracy).to eq(1.0)
    end

    it 'sets status to the given outcome' do
      store.resolve(prediction_id: prediction_id, outcome: :incorrect)
      expect(store.prediction(prediction_id: prediction_id)[:status]).to eq(:incorrect)
    end

    it 'sets resolved_at timestamp' do
      before = Time.now.utc
      store.resolve(prediction_id: prediction_id, outcome: :correct)
      expect(store.prediction(prediction_id: prediction_id)[:resolved_at]).to be >= before
    end

    it 'stores actual value when provided' do
      store.resolve(prediction_id: prediction_id, outcome: :partial, actual: 'disk io at 80%')
      expect(store.prediction(prediction_id: prediction_id)[:actual]).to eq('disk io at 80%')
    end

    it 'stores nil actual when not provided' do
      store.resolve(prediction_id: prediction_id, outcome: :correct)
      expect(store.prediction(prediction_id: prediction_id)[:actual]).to be_nil
    end

    it 'appends to outcomes array' do
      store.resolve(prediction_id: prediction_id, outcome: :correct)
      expect(store.outcomes.size).to eq(1)
    end

    it 'records prediction_id in the outcome entry' do
      store.resolve(prediction_id: prediction_id, outcome: :correct)
      expect(store.outcomes.last[:prediction_id]).to eq(prediction_id)
    end

    it 'records outcome in the outcome entry' do
      store.resolve(prediction_id: prediction_id, outcome: :incorrect)
      expect(store.outcomes.last[:outcome]).to eq(:incorrect)
    end

    it 'returns nil for a non-existent prediction_id' do
      result = store.resolve(prediction_id: 'ghost-id', outcome: :correct)
      expect(result).to be_nil
    end

    it 'caps outcomes array at 500 entries' do
      501.times do
        id = store.write_prediction(prediction: basic_prediction.dup)
        store.resolve(prediction_id: id, outcome: :correct)
      end
      expect(store.outcomes.size).to eq(500)
    end
  end

  describe '#pending' do
    it 'returns only predictions with status :pending' do
      id1 = store.write_prediction(prediction: basic_prediction.dup)
      id2 = store.write_prediction(prediction: basic_prediction.dup)
      store.resolve(prediction_id: id1, outcome: :correct)

      result = store.pending
      expect(result.size).to eq(1)
      expect(result.first[:prediction_id]).to eq(id2)
    end

    it 'returns empty array when no pending predictions' do
      id = store.write_prediction(prediction: basic_prediction.dup)
      store.resolve(prediction_id: id, outcome: :correct)
      expect(store.pending).to be_empty
    end

    it 'returns all stored predictions when none are resolved' do
      3.times { store.write_prediction(prediction: basic_prediction.dup) }
      expect(store.pending.size).to eq(3)
    end
  end

  describe '#accuracy' do
    it 'reads lower retention and query windows on an existing store, preserving explicit windows within capacity' do
      %i[correct incorrect correct incorrect].each do |outcome|
        id = store.write_prediction(prediction: basic_prediction.dup)
        store.resolve(prediction_id: id, outcome: outcome)
      end
      policy = { max_outcomes: 2, accuracy_window: 1, recent_limit: 1 }
      Legion::Settings.with_overlay(extensions: { agentic: { inference: { prediction: policy } } }) do
        expect(store.statistics).to eq(accuracy: 0.0, total_outcomes: 1)
        expect(store.statistics(window: 5)).to eq(accuracy: 0.5, total_outcomes: 2)
        expect(store.recently_resolved.map { |row| row[:outcome] }).to eq([:incorrect])
        expect(store.recently_resolved(limit: 5).size).to eq(2)
        expect(store.recently_resolved(limit: -1)).to be_empty
        id = store.write_prediction(prediction: basic_prediction.dup)
        store.resolve(prediction_id: id, outcome: :correct)
      end
      expect(store.outcomes.map { |row| row[:outcome] }).to eq(%i[incorrect correct])
    end

    it 'returns 0.0 when no outcomes exist' do
      expect(store.accuracy).to eq(0.0)
    end

    it 'returns 1.0 when all outcomes are :correct' do
      3.times do
        id = store.write_prediction(prediction: basic_prediction.dup)
        store.resolve(prediction_id: id, outcome: :correct)
      end
      expect(store.accuracy).to eq(1.0)
    end

    it 'returns 0.0 when all outcomes are :incorrect' do
      3.times do
        id = store.write_prediction(prediction: basic_prediction.dup)
        store.resolve(prediction_id: id, outcome: :incorrect)
      end
      expect(store.accuracy).to eq(0.0)
    end

    it 'computes fractional accuracy correctly' do
      3.times do
        id = store.write_prediction(prediction: basic_prediction.dup)
        store.resolve(prediction_id: id, outcome: :correct)
      end
      id = store.write_prediction(prediction: basic_prediction.dup)
      store.resolve(prediction_id: id, outcome: :incorrect)
      expect(store.accuracy).to eq(0.75)
    end

    it 'defaults window to 100' do
      102.times do
        id = store.write_prediction(prediction: basic_prediction.dup)
        store.resolve(prediction_id: id, outcome: :incorrect)
      end
      2.times do
        id = store.write_prediction(prediction: basic_prediction.dup)
        store.resolve(prediction_id: id, outcome: :correct)
      end
      # window=100: last 100 contain 2 correct out of 100 = 0.02
      expect(store.accuracy(window: 100)).to eq(0.02)
    end

    it 'accepts a custom window parameter' do
      5.times do
        id = store.write_prediction(prediction: basic_prediction.dup)
        store.resolve(prediction_id: id, outcome: :incorrect)
      end
      5.times do
        id = store.write_prediction(prediction: basic_prediction.dup)
        store.resolve(prediction_id: id, outcome: :correct)
      end
      # window=5: last 5 are all :correct
      expect(store.accuracy(window: 5)).to eq(1.0)
      expect(store.statistics(window: 5)).to eq(accuracy: 1.0, total_outcomes: 5)
    end

    it 'counts partial observations in the denominator and excludes expiry entirely' do
      id = store.write_prediction(prediction: basic_prediction.dup)
      store.resolve(prediction_id: id, outcome: :partial)
      id = store.write_prediction(prediction: basic_prediction.dup)
      store.resolve(prediction_id: id, outcome: :expired)
      id = store.write_prediction(prediction: basic_prediction.dup)
      store.resolve(prediction_id: id, outcome: :correct)
      expect(store.accuracy).to eq(0.5)
      expect(store.recently_resolved.map { |row| row[:outcome] }).to eq(%i[partial correct])
    end
  end

  describe '#count' do
    it 'returns 0 for a new store' do
      expect(store.count).to eq(0)
    end

    it 'returns the total number of stored predictions' do
      5.times { store.write_prediction(prediction: basic_prediction.dup) }
      expect(store.count).to eq(5)
    end

    it 'counts resolved predictions as well as pending ones' do
      id = store.write_prediction(prediction: basic_prediction.dup)
      store.resolve(prediction_id: id, outcome: :correct)
      store.write_prediction(prediction: basic_prediction.dup)
      expect(store.count).to eq(2)
    end
  end
end
