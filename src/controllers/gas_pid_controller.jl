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
    emergency_mode::Symbol
end

function GasPIDController(; Kp=1.0 , Ki=0.05 , Kd=0.0, ref_linepack=4.21e6, ref_pressure=75, ref_loc=1, kwargs...)
    return GasPIDController(Kp, Ki, Kd, 0.0, 0.0, ref_linepack, ref_pressure, ref_loc, :regular)
end

function reset!(controller::GasPIDController)
    controller.emergency_mode = :regular
    controller.int_e = 0.0
    controller.e_prev = 0.0
end

function display(controller::GasPIDController)
    print("status=$(controller.emergency_mode) | ")
end

function GasPwrCoSim.control!(model::LinepackModel, controller::GasPIDController, t, shared)
    error = controller.ref_linepack - model.linepack
    controller.int_e += error 
    out = controller.Kp * error + controller.Ki * controller.int_e + controller.Ki * (error - controller.e_prev)
    controller.e_prev = error
    model.injection = model.max_injection * clamp(out,0.0,1.0)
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
    nothing
end
