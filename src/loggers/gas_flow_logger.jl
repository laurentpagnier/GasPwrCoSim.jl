export GasFlowLogger

mutable struct GasFlowLogger <: Logger
    nodal_flows::Vector{Vector{Float64}}
    time::Vector{Float64}
end

function GasFlowLogger(; kwargs...)
    GasFlowLogger(Vector{Float64}[],Float64[])
end

function GasPwrCoSim.reset!(logger::GasFlowLogger)
    logger.nodal_flows = Vector{Float64}[]
    logger.time = Float64[]
end


function GasPwrCoSim.record!(logger::GasFlowLogger, gas_sys::GasNetworkModel, t::Float64)
    push!(logger.nodal_flows, copy(gas_sys.nodal_flows))
    push!(logger.time, t)
end

