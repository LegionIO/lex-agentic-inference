# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Inference
        module HypothesisTesting
          module Helpers
            module Constants
              STATUS_LABELS = {
                proposed:     'Proposed',
                testing:      'Testing',
                confirmed:    'Confirmed',
                disconfirmed: 'Disconfirmed',
                inconclusive: 'Inconclusive'
              }.freeze

              CONFIDENCE_LABELS = [
                [0.9..1.0,  'certain'].freeze,
                [0.7...0.9, 'confident'].freeze,
                [0.5...0.7, 'leaning'].freeze,
                [0.3...0.5, 'uncertain'].freeze,
                [0.0...0.3, 'agnostic'].freeze
              ].freeze
            end
          end
        end
      end
    end
  end
end
