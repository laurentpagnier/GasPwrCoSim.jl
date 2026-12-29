export OPFModel

import Interpolations.LinearInterpolation
import Interpolations.Extrapolation
using Ipopt, SparseArrays, LinearAlgebra

include("opf_util.jl")

(dic::Dict{String, <:Extrapolation})(t::T)  where T <: Real = Dict([k => v(t) for (k,v) in dic])

mutable struct OPFModel <: PowerSystem
    units::Vector{Unit}
    demand::Union{Dict{String,<:Extrapolation}, Dict{String, Function}}
    PMModel::Dict{String, Any} # a PowerModels model
    reserve::Float64
end


function OPFModel(;
        pwr_folder = "../data/power_data",
        PM_case = nothing,
        reserve = 450.0, # in MW 
        dt = 5, # min
        init_interval = nothing,
        #elc_demand = t -> 10_000.0, # MW
        load_shedding_cost = 20_000.0, # $/MWh
        kwargs...
    ) 
      
    df = DataFrame(CSV.File(joinpath(pwr_folder, "demand_profile.csv")))
    elc_demand = Dict([k => LinearInterpolation(df[:,:time], df[:,Symbol(k)]./100)  for k in setdiff(names(df), ["time"])]) # 100 = BaseMVA
    PM_case = isnothing(PM_case) ? pwr_folder * "/network.json" : PM_case
    PMModel = PowerModels.parse_file(PM_case)
    units = create_fleet(PMModel, dt = dt)
    add_energy_not_serve_price!(PMModel)
    pwr_sys = OPFModel(units, elc_demand, PMModel, reserve)
end


function update_demand!(model::OPFModel, t)
    for (i,d) in model.demand(60*t)
        model.PMModel["load"][i]["pd"] = d
    end
end


function update_gen_status!(model::OPFModel)
    for (i,u) in enumerate(model.units)
        if is_generating(u)
            model.PMModel["gen"]["$i"]["gen_status"] = 1
        else
            model.PMModel["gen"]["$i"]["gen_status"] = 0
        end
    end
end


function get_hourly_generation_cost(model::OPFModel)
    cost = 0.0
    sb = model.PMModel["baseMVA"]
    for (i, g) in model.PMModel["gen"]
        marginal_cost = is_on_gas(model.units[parse(Int,i)]) ? model.units[parse(Int,i)].cost[:main_cost] : 
            model.units[parse(Int,i)].cost[:sec_cost]
        cost += sb*g["pg"] * marginal_cost
    end
    cost
end

function get_hourly_shedding_cost(model::OPFModel)
    shed = 0.0
    sb = model.PMModel["baseMVA"]
    for (i,l) in model.PMModel["load"]
        shed += sb*l["shed"] * l["ENS_price"]
    end
    
    for (i,g) in model.PMModel["gen"]
        if "shed_g" ∈ keys(g)
            shed += sb*g["shed_g"] * 10000 #!!!!!! FIX THIS
        end
    end
    
    shed
end


function get_sys_shedding(model::OPFModel)
    shed = 0.0
    sb = model.PMModel["baseMVA"]
    for (i,l) in model.PMModel["load"]
        shed += sb*l["shed"]
    end
    shed
end

function step!(model::OPFModel, t)
    # update the PowerModels models
    update_demand!(model, t)
    update_gen_status!(model)
    for (i, g) in model.PMModel["gen"]
        g["pg"] = 0.0 # reset power outputs
    end
    
    # run an OPF with the updated model
    res = solve_model(model.PMModel, DCWithShedPPowerModel, optimizer_with_attributes(Ipopt.Optimizer, "print_level" =>0), build_opf_w_shed)

    PowerModels.update_data!(model.PMModel, res["solution"])
    for (i, g) in model.PMModel["gen"]
        model.units[parse(Int,i)].p = 100*g["pg"]
    end
    nothing
end


function reset!(model::OPFModel)
    model.units .|>  u -> u.status = :offline
    GasPwrCoSim.update_demand!(model, 0.0)
    sys_demand = get_system_demand(model.PMModel)
    reserve = model.reserve
    units = model.units

    random_initial_dispatch!(units, sys_demand, reserve)
    GasPwrCoSim.update_gen_status!(model)

    # reset the MP case and and run an OPF
    reset_generator_pmmodel!(model.PMModel)
    reset_load_pmmodel!(model.PMModel)

    res = GasPwrCoSim.solve_model(model.PMModel, GasPwrCoSim.DCWithShedPPowerModel,
        GasPwrCoSim.optimizer_with_attributes(GasPwrCoSim.Ipopt.Optimizer, "print_level" =>0),
        GasPwrCoSim.build_opf_w_shed, setting=Dict("output" => Dict("duals" => true)))
    GasPwrCoSim.PowerModels.update_data!(model.PMModel, res["solution"])

    missing_power = shutdown_shed_gen!(model)
    
    id_off = get_off_unit_id(model)
    sens = check_line2unit_sensitivity(model)
    id_sorted = [id_off[i] for i in sortperm(sens[id_off], rev=false)]
 
    for i in id_sorted
        set_online!(model.units[i])
        missing_power -= model.units[i].pmax / model.PMModel["baseMVA"]
        if missing_power < 0
            break
        end
    end
    GasPwrCoSim.update_gen_status!(model)

    res = GasPwrCoSim.solve_model(model.PMModel, GasPwrCoSim.DCWithShedPPowerModel,
        GasPwrCoSim.optimizer_with_attributes(GasPwrCoSim.Ipopt.Optimizer, "print_level" =>0),
        GasPwrCoSim.build_opf_w_shed, setting=Dict("output" => Dict("duals" => true)))
    GasPwrCoSim.PowerModels.update_data!(model.PMModel, res["solution"])
    nothing
end


function random_initial_dispatch!(units, sys_demand, reserve)
    gen = 0.0
    pool = collect(1:length(units))
    while gen < sys_demand + reserve && !isempty(pool)
        id = rand(pool)
        deleteat!(pool, findfirst(pool .== id))
        
        if typeof(units[id]) ==  GasPwrCoSim.GasDieselUnit
            units[id].status = :main_fuel 
        else
            units[id].status = :online
        end
        gen += units[id].pmax
    end
end


function check_line2unit_sensitivity(model, tol=1E-3)
    # check congestion through line dual variables
    mu_fr = zeros(length(model.PMModel["branch"]))
    mu_to = zeros(length(model.PMModel["branch"]))
    
    for (i, b) in model.PMModel["branch"]
        mu_fr[parse(Int,i)] = b["mu_sm_fr"] 
        mu_to[parse(Int,i)] = b["mu_sm_to"]
    end
    
    #id_off = findall([g["gen_status"] == 0 for (i, g) in model.PMModel["gen"]]) # is that right?
    #bus_id = [g["gen_bus"] for (i, g) in model.PMModel["gen"]]

    bus_id = zeros(Int, length(model.PMModel["gen"]))
    for (i, g) in model.PMModel["gen"]
        bus_id[parse(Int,i)] = g["gen_bus"]
    end
    
    id_to = findall(abs.(mu_to) .> tol)
    id_fr = findall(abs.(mu_fr) .> tol)

    #start units that reduce the congestion
    ptdf = GasPwrCoSim.calc_eigen_ptdf(model.PMModel)

    sensitivity = vec(sum([-ptdf[id_to, bus_id];  ptdf[id_fr, bus_id]], dims=1))
    #sens_order = sortperm(sensitivity, rev=true)
    #return sensitivity, sens_order
    return sensitivity
end


function get_system_demand(pmmodel)
    demand = 0.0
    sb = pmmodel["baseMVA"]
    for (i, l) in pmmodel["load"]
        demand += sb*l["pd"]
    end
    demand
end


function reset_generator_pmmodel!(pmmodel)
    for (i, g) in pmmodel["gen"]
        if "shed_g" ∈ keys(g)
            g["shed_g"] = 0.0 # reset
        end
        g["pg"] = 0.0 # reset power outputs
    end
end


function reset_load_pmmodel!(pmmodel)
    for (i, l) in pmmodel["load"]
        if "shed" ∈ keys(l)
            l["shed"] = 0.0 # reset
        end
    end
end



function shutdown_shed_gen!(model, tol=1E-3)
    missing_power = 0.0 
    for (i, g) in model.PMModel["gen"]
        if "shed_g" ∈ keys(g)
            if g["shed_g"] > tol
                #missing_power += g["pg"] - g["shed_g"]
                missing_power += g["pmax"]
                g["gen_status"] == 0 
                model.units[parse(Int,i)].status = :offline
            end
            g["shed_g"] = 0.0 # reset power outputs
        end
        g["pg"] = 0.0 # reset power outputs
    end
    reset_load_pmmodel!(model.PMModel)
    missing_power
end

function get_off_unit_id(model)
    id_off = Int[]
    for (i, g) in model.PMModel["gen"]
        if g["gen_status"] == 0
            push!(id_off, parse(Int, i))
        end
    end
    id_off
end


function calc_eigen_ptdf(data)
    # this definition of the ptdf is equivalent to fully distributed
    # slack instead of the single slack implemented in MPs.jl
    id1 = Int[]
    id2 = Int[]
    id = Int[]
    b_vec = Float64[]
    n = length(data["branch"])
    for (i, b) in data["branch"]
        push!(id1, b["f_bus"])
        push!(id2, b["t_bus"])
        push!(id, b["index"])
        #push!(b_vec, 1 / b["br_x"])
        push!(b_vec,  -imag(1.0 / (b["br_r"] +im*b["br_x"])))
    end
    id_perm = sortperm(id)
    b_vec = b_vec[id_perm]
    
    B = sparse([id1[id_perm];id2[id_perm]], [1:n;1:n], [-ones(n);ones(n)])
    L =  B * (b_vec .* B')
    d, v = eigen(Matrix(L))
    d[abs.(d) .> 1E-4] =  1 ./ d[abs.(d) .> 1E-4]
    Linv = v * (d .* v')
    
    return b_vec .* (B'*Linv)
end


function GasPwrCoSim.display(model::OPFModel)
    p_act = sum(GasPwrCoSim.is_acting(u) ? u.pmax : 0.0 for u in model.units) |> v -> round(v,digits=1)
    p = sum(GasPwrCoSim.is_generating(u) ? u.pmax : 0.0 for u in model.units) |> v -> round(v,digits=1)
    p_off = sum(u.status == :offline ? u.pmax : 0.0 for u in model.units) |> v -> round(v,digits=1)
    demand = [l["pd"] for (i,l) in model.PMModel["load"]] |> sum
    demand = round(Int, model.PMModel["baseMVA"] * demand)
    shed =  round(Int, GasPwrCoSim.get_sys_shedding(model))
    print("fleet=(gen:$p, act:$p_act, off:$p_off) | shed=$shed | demand=$demand | ")
end
