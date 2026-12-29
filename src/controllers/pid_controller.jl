export PIDController

function PIDController(;kwargs...)  
    shared_features=Dict{Symbol,Any}(:emergency_mode=>:regular)
    JointController(
        pwr_cont_model=SimpleUnitCommitment,
        gas_cont_model=GasPIDController,
        shared_features=shared_features; kwargs...)
end
