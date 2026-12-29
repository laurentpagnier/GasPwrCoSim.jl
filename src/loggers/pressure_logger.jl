export PressureLogger

mutable struct PressureLogger <: Logger
    pressure::Vector{Vector{Float64}}
    time::Vector{Float64}
end

function PressureLogger(; kwargs...)
    PressureLogger(Vector{Float64}[],Float64[])
end

function GasPwrCoSim.reset!(logger::PressureLogger)
    logger.pressure = Vector{Float64}[]
    logger.time = Float64[]
end


function GasPwrCoSim.record!(logger::PressureLogger, gas_sys::GasNetworkModel, t::Float64)
    push!(logger.pressure, copy(gas_sys.nodal_pressure))
    push!(logger.time, t)
end
