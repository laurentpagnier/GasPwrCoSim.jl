export JointController

struct JointController <: Controller
    pwr_controller
    gas_controller
    shared_features::Dict{Symbol,Any}
    shared_default::Dict{Symbol,Any}
end

function JointController(;
        pwr_cont_model = NoController,
        gas_cont_model = NoController,
        shared_features = Dict{Symbol,Any}(),
        kwargs...
    )  
    pwr_controller = pwr_cont_model(;kwargs...)    
    gas_controller = gas_cont_model(;kwargs...)
    JointController(pwr_controller, gas_controller, shared_features, deepcopy(shared_features))
end


function control!(pwr_sys::PowerSystem, gas_sys::GasSystem, controller::JointController, t)
    control!(pwr_sys, controller.pwr_controller, t, controller.shared_features)
    control!(gas_sys, controller.gas_controller, t, controller.shared_features)
    nothing
end


function display(controller::JointController)
    display(controller.pwr_controller)
    display(controller.gas_controller)
    nothing
end

function GasPwrCoSim.reset!(controller::JointController)
    for k in keys(controller.shared_default)
        controller.shared_features[k] = deepcopy(controller.shared_default[k])
    end
    reset!(controller.pwr_controller)
    reset!(controller.gas_controller)
    nothing
end
