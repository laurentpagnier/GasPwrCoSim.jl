#export Unit
include("units/gas_diesel_unit.jl")
include("units/generic_unit.jl")


function set_output!(unit::Unit, p)
    unit.p = max(min(p, unit.pmax), unit.pmin)
    nothing
end


function create_fleet(
        model::Dict{String, Any};
        prob_per_class = Dict(
            :super_reliable => Dict(:p_abort => 0.01, :p_succ => 0.98, :p_fail => 0.01, :p_start => 0.95),
            :reliable => Dict(:p_abort => 0.05, :p_succ => 0.9, :p_fail => 0.05, :p_start => 0.90),
            :fairly_reliable => Dict(:p_abort => 0.10, :p_succ => 0.8, :p_fail => 0.10, :p_start => 0.80),
            :unreliable => Dict(:p_abort => 0.15, :p_succ => 0.70, :p_fail => 0.15, :p_start => 0.70)
        ),
        class = :reliable,
        dt = 5.0
)

    # load units
    sb = model["baseMVA"]
    units = GasPwrCoSim.Unit[]
    #for (i, g) in model["gen"]
    for i in 1:length(model["gen"])
        g = model["gen"]["$i"]
        if g["main_fuel"] == "natural gas"
            push!(units, GasDieselUnit(pmin = sb*g["pmin"], pmax = sb*g["pmax"],
                gas_loc = g["gas_loc"],
                cost = Dict(:main_cost => g["main_cost"], :sec_cost => g["sec_cost"]),
                prob = prob_per_class[Symbol(class)],
                trans_steps = div(g["transition_duration"], dt)-1,
                start_steps = div(g["start_duration"], dt)-1, pwr_bus = g["gen_bus"],)
                )
        else
            push!(units, GenericUnit(pmin = sb*g["pmin"], pmax = sb*g["pmax"],
                cost = Dict(:main_cost => g["main_cost"], :sec_cost => g["sec_cost"]),
                prob = prob_per_class[Symbol(class)],
                start_steps = div(g["start_duration"], dt)-1, pwr_bus = g["gen_bus"],)
                )
        end
    end

    units
end


