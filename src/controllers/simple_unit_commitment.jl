export SimpleUnitCommitment
#using GasPwrCoSim

mutable struct SimpleUnitCommitment
    max_act::Int
end

function SimpleUnitCommitment(; max_act= 5, kwargs...)
    return SimpleUnitCommitment(max_act)
end

reset!(controller::SimpleUnitCommitment) = nothing
display(controller::SimpleUnitCommitment) = nothing


function control!(model::CongestionFreeModel, controller::SimpleUnitCommitment, t, shared)
    #check the number of busy unit
    # TODO check if it's the last step of the process, in which case it 
    # shouldn't count as busy
    used_act = sum([is_starting(u) || is_transitioning(u) for u in model.units])
    avail_act = max(controller.max_act - used_act, 0.0)
    #avail_act = copy(controller.max_act)
    units = model.units
    action = repeat([:do_nothing],length(units))
    
    if shared[:emergency_mode] == :regular
        #pool = findall([u.status == :offline for u in units])
        avail_units = findall([u.status == :sec_fuel for u in units])
        while avail_act > 0 && length(avail_units) > 0
            id = rand(1:length(avail_units))
            action[avail_units[id]] = :transition
            deleteat!(avail_units, id)
            avail_act -= 1
        end
    end
    
    if shared[:emergency_mode] == :emergency
        # check if in a load shed situation
        #k = controler.max_act
        avail_units = findall([u.status == :main_fuel for u in units])
        #avail_units = findall((env.params.class .== policy.favored_class) .& is_on_main)
        n = length(avail_units)
        while avail_act > 0 && length(avail_units) > 0
            id = rand(1:length(avail_units))
            action[avail_units[id]] = :transition
            deleteat!(avail_units, id)
            avail_act -= 1
            # TODO better selection based on pressures (min first)
        end
    end
    demand = get_current_demand(model, t)
    direction, amount = trival_fleet_adjustment(model, demand)
    if direction == :startup
        pool = findall([u.status == :offline for u in units])
        while amount > 0.0
            if avail_act == 0 || isempty(pool)
                 break   
            end
            id = rand(pool)
            action[id] = controller.emergency_mode == :regular ? :start_main : :start_sec
            deleteat!(pool, pool .== id)
            avail_act -= 1
            amount -= units[id].pmax
        end    
    elseif direction  == :shutdown
        # first stop unit running on gas
        
        pool = findall([u.status ∈ [:main_fuel, :sec_fuel] for u in units])
        while amount > 0.0
            if avail_act == 0 || isempty(pool)
                 break   
            end
            id = rand(pool)
            action[id] = :shutdown
            deleteat!(pool, pool .== id)
            avail_act -= 1
            amount -= units[id].pmax
        end
    end

    for (i, a) in enumerate(action)
        action_on_unit!(units[i], a)
    end
    nothing
end


function GasPwrCoSim.control!(model::OPFModel, controller::SimpleUnitCommitment, t, shared)
    #check the number of busy unit
    used_act = sum([GasPwrCoSim.is_acting(u) for u in model.units])
    avail_act = max(controller.max_act - used_act, 0.0)
    units = model.units
    action = repeat([:do_nothing],length(units))
    
    if shared[:emergency_mode] == :regular
        #pool = findall([u.status == :offline for u in units])
        avail_units = findall([u.status == :sec_fuel for u in units])
        while avail_act > 0 && length(avail_units) > 0
            id = rand(1:length(avail_units))
            action[avail_units[id]] = :transition
            deleteat!(avail_units, id)
            avail_act -= 1
        end
    end
    
    if shared[:emergency_mode] == :emergency
        # check if in a load shed situation
        #k = controler.max_act
        avail_units = findall([u.status == :main_fuel for u in units])
        #avail_units = findall((env.params.class .== policy.favored_class) .& is_on_main)
        n = length(avail_units)
        while avail_act > 0 && length(avail_units) > 0
            id = rand(1:length(avail_units))
            action[avail_units[id]] = :transition
            deleteat!(avail_units, id)
            avail_act -= 1
            # TODO better selection based on pressures (min first)
        end
    end
    
    ptdf = calc_eigen_ptdf(model.PMModel)
    demand = model.PMModel["baseMVA"] * sum([v for (i,v) in  get_current_demand(model, t)])
    direction, amount = trival_fleet_adjustment(model, demand)
    # select units to shut based on their effects on
    # normalized flows
    fn = zeros(length(model.PMModel["branch"]))
    fmax = zeros(length(model.PMModel["branch"]))
    for (i,b) in model.PMModel["branch"]
        fn[parse(Int, i)] = b["pf"] / b["rate_a"]
        fmax[parse(Int, i)] = b["rate_a"]
    end
     
    bus_id = [g["gen_bus"] for (i, g) in model.PMModel["gen"]]
    fnabs = sort(abs.(fn), rev=true)
    selected = max(findfirst( fnabs .< 0.9), 5) # any number of 90% or more or 5 lines
    id_perm = sortperm(abs.(fn), rev=true)
    f_sense = 2*(fn[id_perm[1:selected]] .> 0.0) .- 1 # will inverse the ptdf entries if flow is reverse
    
    if direction == :shutdown
        id_on = findall([u.status ∈ [:main_fuel, :sec_fuel] for u in units])
        # TODO
        sensitivity = vec(sum(f_sense .* ptdf[id_perm[1:selected],bus_id[id_on]], dims=1))
        sens_order = sortperm(sensitivity)
        i = 1
        while amount > 0.0  && i <= length(id_on) && avail_act > 0
            action[id_on[sens_order[i]]] = :shutdown
            amount -= units[id_on[sens_order[i]]].pmin
            avail_act -= 1
            i += 1
        end
    end

    if direction == :startup
        id_off = findall([u.status == :offline for u in units])
        sensitivity = vec(sum(f_sense .* ptdf[id_perm[1:selected],bus_id[id_off]], dims=1))
        sens_order = sortperm(sensitivity,rev=true)
        i = 1
        while amount > 0.0 && i <= length(id_off) && avail_act > 0
            if typeof(units[id_off[sens_order[i]]]) == GasPwrCoSim.GasDieselUnit
                action[id_off[sens_order[i]]] = shared[:emergency_mode] == :regular ? :start_main : :start_sec
            else
                action[id_off[sens_order[i]]] = :start
            end
            amount -= units[id_off[sens_order[i]]].pmax
            avail_act -= 1
            i += 1
        end
    end

    for (i, a) in enumerate(action)
        GasPwrCoSim.action_on_unit!(units[i], a)
    end
    nothing
end


function trival_fleet_adjustment(model, demand)
    gen_min = [is_generating(u) ? u.pmin : 0.0 for u in model.units] |> sum
    gen_max = [is_generating(u) ? u.pmax : 0.0 for u in model.units] |> sum
    reserve = model.reserve
    if  demand  < gen_min
        amount = gen_min - demand
        return :shutdown, amount
    elseif gen_max < demand + reserve
        amount = demand + reserve - gen_max
        return :startup, amount
    else
        return :do_nothing, 0. 
    end
end


function display(controller::SimpleUnitCommitment, shared_features::Dict{Symbol,Any})
    print(shared_features[:emergency_mode])
end
