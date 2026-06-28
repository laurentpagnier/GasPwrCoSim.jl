export SimpleController

function SimpleController(;kwargs...)  
    shared_features=Dict{Symbol,Any}(:emergency_mode=>:regular)
    JointController(
        pwr_cont_model=SimpleUnitCommitment,
        gas_cont_model=GasBangController,
        shared_features=shared_features; kwargs...)
end
