export GasPIDController
#using GasPwrCoSim

mutable struct GasPIDController <: GasPwrCoSim.Controller
    Kp::Real
    Ki::Real
    Kd::Real
    int_e::Float64
    e_prev::Float64
    ref_linepack
    ref_pressure
    ref_loc::Int
    pressure_emergency
    pressure_recovery
    linepack_emergency
    linepack_recovery
end

function GasPIDController(; Kp=1.0 , Ki=0.05 , Kd=0.0, ref_linepack=4.21e6, ref_pressure=75, ref_loc=1,
    pressure_emergency=65.0, pressure_recovery=70.0, linepack_emergency=0.0, linepack_recovery=1.0, kwargs...)
    return GasPIDController(Kp, Ki, Kd, 0.0, 0.0, ref_linepack, ref_pressure, ref_loc,
        pressure_emergency, pressure_recovery, linepack_emergency, linepack_recovery)
end

function reset!(controller::GasPIDController)
    controller.int_e = 0.0
    controller.e_prev = 0.0
end

display(controller::GasPIDController) = nothing

function GasPwrCoSim.control!(model::LinepackModel, controller::GasPIDController, t, shared)
    error = controller.ref_linepack - model.linepack
    controller.int_e += error 
    out = controller.Kp * error + controller.Ki * controller.int_e + controller.Ki * (error - controller.e_prev)
    controller.e_prev = error
    model.injection = model.max_injection * clamp(out,0.0,1.0)
    
    if model.linepack < controller.emergency && shared[:emergency_mode] == :regular
        shared[:emergency_mode] = :emergency
    elseif model.linepack > controller.linepack_recovery && shared[:emergency_mode] == :emergency
        shared[:emergency_mode] = :regular
    end
    nothing
end

function GasPwrCoSim.control!(model::GasNetworkModel, controller::GasPIDController, t, shared)
    error = controller.ref_pressure - model.nodal_pressure[controller.ref_loc]
    controller.int_e += error
    out = controller.Kp * error + controller.Ki * controller.int_e + controller.Ki * (error - controller.e_prev)
    controller.e_prev = error
    for k in keys(model.max_injections)
        model.gas_injections[k] = clamp(out,0.0,1.0) * model.max_injections[k]
    end
    
    above_recovery = true
    for i in keys(model.gas_injections)
        pressure = model.nodal_pressure[i]
        if pressure < controller.pressure_recovery
            above_recovery = false
        end
        
        if pressure < controller.pressure_emergency && shared[:emergency_mode] == :regular
            shared[:emergency_mode] = :emergency
        end
    end
    if above_recovery && shared[:emergency_mode] == :emergency
        shared[:emergency_mode] = :regular
    end
    nothing
end




