# frozen_string_literal: true

require 'legion/logging'

module Legion
  module Extensions
    module Agentic
      module Inference
        module Magnet
          module Runners
            module CognitiveMagnet
              include Legion::Logging::Helper
              include Legion::Extensions::Helpers::Lex if Legion::Extensions.const_defined?(:Helpers, false) &&
                                                          Legion::Extensions::Helpers.const_defined?(:Lex, false)

              extend self

              def create_pole(polarity:, content:, strength: 0.5, material_type: :iron,
                              domain: :general, engine: nil, **)
                unless Helpers::Constants.valid_polarity?(polarity)
                  log.warn('action=create_pole reason=invalid_polarity')
                  return { success: false, error: :invalid_polarity,
                           valid_polarities: Helpers::Constants::POLARITY_TYPES }
                end

                unless Helpers::Constants.valid_material?(material_type)
                  log.warn('action=create_pole reason=invalid_material')
                  return { success: false, error: :invalid_material,
                           valid_materials: Helpers::Constants::MATERIAL_TYPES }
                end

                eng    = engine || magnet_engine
                result = eng.create_pole(
                  polarity:      polarity,
                  content:       content,
                  strength:      strength,
                  material_type: material_type,
                  domain:        domain
                )

                if result.is_a?(Hash) && result[:error]
                  log.warn "[cognitive_magnet] create_pole failed: #{result[:error]}"
                  return { success: false, **result }
                end

                log.info "[cognitive_magnet] pole created id=#{result.id} " \
                         "polarity=#{polarity} strength=#{strength}"
                { success: true, pole: result.to_h }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :create_pole)
                { success: false, error: :argument_error, message: e.message }
              end

              def create_field(name:, engine: nil, **)
                eng    = engine || magnet_engine
                result = eng.create_field(name: name)

                if result.is_a?(Hash) && result[:error]
                  log.warn "[cognitive_magnet] create_field failed: #{result[:error]}"
                  return { success: false, **result }
                end

                log.info "[cognitive_magnet] field created id=#{result.id}"
                { success: true, field: result.to_h }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :create_field)
                { success: false, error: :argument_error, message: e.message }
              end

              def magnetize(pole_id:, rate: Helpers::Constants::ATTRACTION_RATE, engine: nil, **)
                eng    = engine || magnet_engine
                result = eng.magnetize(pole_id, rate: rate)

                if result[:error]
                  log.warn "[cognitive_magnet] magnetize failed: #{result[:error]}"
                  return { success: false, **result }
                end

                log.info "[cognitive_magnet] magnetized id=#{pole_id} strength=#{result[:strength]}"
                { success: true, **result }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :magnetize)
                { success: false, error: :argument_error, message: e.message }
              end

              def interact(pole_a_id:, pole_b_id:, engine: nil, **)
                eng    = engine || magnet_engine
                result = eng.interact(pole_a_id, pole_b_id)

                if result[:error]
                  log.warn "[cognitive_magnet] interact failed: #{result[:error]}"
                  return { success: false, **result }
                end

                log.info "[cognitive_magnet] interaction type=#{result[:type]} " \
                         "force=#{result[:force].round(4)}"
                { success: true, **result }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :interact)
                { success: false, error: :argument_error, message: e.message }
              end

              def list_poles(engine: nil, limit: 50, **)
                eng   = engine || magnet_engine
                poles = eng.poles.values.first(limit).map(&:to_h)
                log.debug "[cognitive_magnet] list_poles count=#{poles.size}"
                { success: true, poles: poles, count: poles.size }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :list_poles)
                { success: false, error: :argument_error, message: e.message }
              end

              def magnetic_status(engine: nil, **)
                eng    = engine || magnet_engine
                report = eng.field_report
                log.debug "[cognitive_magnet] status: poles=#{report[:total_poles]} " \
                          "fields=#{report[:total_fields]} interactions=#{report[:total_interactions]}"
                { success: true, report: report }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :magnetic_status)
                { success: false, error: :argument_error, message: e.message }
              end

              private

              def magnet_engine
                @magnet_engine ||= Helpers::MagnetEngine.new
              end
            end
          end
        end
      end
    end
  end
end
