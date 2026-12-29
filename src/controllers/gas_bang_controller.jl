export GasBangController

mutable struct GasBangController
    linepack_min
    linepack_max
    linepack_emergency
    linepack_recovery
    pressure_min
    pressure_max
    pressure_emergency
end


function GasBangController(;linepack_min=3.789e6, linepack_max=4.21E6, linepack_emergency=3.368e6, linepack_recovery=3.9995e6,
    pressure_min=60, pressure_max=80, pressure_emergency=55.0, kwargs...)
    GasBangController(linepack_min, linepack_min, linepack_emergency, linepack_recovery,
    pressure_min, pressure_max, pressure_emergency)
end


function reset!(controller::GasBangController)
    #controller.emergency_mode = :regular
end



function control!(model::LinepackModel, controller::GasBangController, t, shared)
    if model.linepack < controller.linepack_min
        model.injection = model.max_injection
    elseif model.linepack > controller.linepack_max
        model.injection = 0.0
    end
    
    if model.linepack < controller.linepack_emergency && shared[:emergency_mode] == :regular
        shared[:emergency_mode] = :emergency
    elseif model.linepack > controller.linepack_recovery && shared[:emergency_mode] == :emergency
        shared[:emergency_mode] = :regular
    end
    nothing
end

display(controller::GasBangController) = nothing

function control!(model::GasNetworkModel, controller::GasBangController, t, shared)
    above_min = true
    for i in keys(model.gas_injections)
        pressure = model.nodal_pressure[i]
        if pressure < controller.pressure_min
            model.gas_injections[i] = model.max_injections[i]
            above_min = false
        elseif controller.pressure_max < pressure
            model.gas_injections[i] = 0.0
        end
        
        if pressure < controller.pressure_emergency && shared[:emergency_mode] == :regular
            shared[:emergency_mode] = :emergency
        end
    end
    if above_min && shared[:emergency_mode] == :emergency
        shared[:emergency_mode] = :regular
    end
    nothing
end

