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
    sf = controller.shared_features
    cont = controller.pwr_controller
    arg = Tuple{typeof(cont), Dict{Symbol,Any}}
    hasmethod(display, arg) ? display(cont, sf) : display(cont)
    cont = controller.gas_controller
    arg = Tuple{typeof(cont), Dict{Symbol,Any}}
    hasmethod(display, arg) ? display(cont, sf) : display(cont)
    nothing
end

function GasPwrCoSim.reset!(controller::JointController)
    for (k,v) in controller.shared_default
        controller.shared_features[k] = deepcopy(v)
    end
    reset!(controller.pwr_controller)
    reset!(controller.gas_controller)
    nothing
end
