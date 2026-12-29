mutable struct GenericUnit <: Unit
    pmin::Real
    pmax::Real
    p::Real
    start_steps::Int
    cost::Dict{Symbol, Any}
    prob::Dict{Symbol, Any}
    pwr_bus::Int
    status::Symbol
    state2int::Dict{Symbol, Int}
    int2state::Dict{Int, Symbol}
    act2int::Dict{Symbol, Int}
    int2act::Dict{Int, Symbol}
end

is_generating(u::GenericUnit) = u.status == :online
is_starting(u::GenericUnit) = contains(string(u.status), "start")
is_acting(u::GenericUnit) = is_starting(u)
is_offline(u::GenericUnit) = u.status == :offline

function set_online!(unit::GasPwrCoSim.GenericUnit)
    unit.status = :online
    nothing
end



function GenericUnit(;pmin = 75, pmax = 125, pressure_out = 50,
    status=:offline, p = 0.0, start_steps = 1, pwr_bus = 0,
    cost = Dict(:main_cost => 30, :sec_cost => 400),
    prob = Dict(:p_start => 0.95),
    state2int = Dict{Symbol, Int}(:online => 1, :offline => 2),
    int2act = Dict{Int,Symbol}(1 => :do_nothing, 4 => :start, 3 => :shutdown)
    )
    
        
    for i = 1:start_steps
        push!(state2int, Symbol("start_$i") => length(state2int)+1)
    end
    
    # create the two reciprocal dictionaries
    act2int = Dict{Symbol,Int64}()
    for e in int2act
        push!(act2int, e.second => e.first)
    end

    int2state = Dict{Int64,Symbol}()
    for e in state2int
        push!(int2state, e.second => e.first)
    end
    
    GenericUnit(pmin, pmax, p,
        start_steps, cost, prob, pwr_bus, status,
        state2int, int2state, act2int, int2act)
        
end


function action_on_unit!(unit::GenericUnit, a::Symbol)
    changed = false # here to make sure that the state is update only once
    if unit.status == :online
        if a == :shutdown
            unit.status = :offline
        else
            if a != :do_nothing
                @warn "Action \"$(a)\" is not available when unit status is \"$(unit.status)\". Used :do_nothing instead."
            end
        end
        changed = true
    end
    

    if unit.status == :offline && changed == false
        if a == :start
            outcome = rand(Categorical([unit.prob[:p_start]; 1-unit.prob[:p_start]]))
            if outcome == 1
                #unit.status = :main_fuel
                unit.status = unit.start_steps > 0 ? :start_1 : :online
            else
                unit.status = :offline
            end  
        else
            if a != :do_nothing
                @warn "Action \"$(a)\" is not available when unit status is \"$(unit.status)\". Used :do_nothing instead."
            end
        end
        changed = true
    end
    
    # intermediate start states
    for i = 1:unit.start_steps-1
        if unit.status == Symbol("start_$i")  && changed == false
            if a == :shutdown
                unit.status = :offline
            else
                if a != :do_nothing
                    @warn "Action \"$(a)\" is not available when unit status is \"$(unit.status)\". Used :do_nothing instead"
                end
                outcome = rand(Categorical([unit.prob[:p_start]; 1-unit.prob[:p_start]]))
                if outcome == 1
                    unit.status = Symbol("start_$(i+1)")
                else
                    unit.status = :offline
                end
            end
            changed = true
        end
    end

    if unit.status == Symbol("start_$(unit.start_steps)") && changed == false
        if a == :shutdown
            unit.status = :offline
        else
            if a != :do_nothing
                @warn "Action \"$(a)\" is not available when unit status is \"$(unit.status)\". Used :do_nothing instead."
            end
            outcome = rand(Categorical([unit.prob[:p_start]; 1-unit.prob[:p_start]]))
            if outcome == 1
                unit.status = :online
            else
                unit.status = :offline
            end
        end
        changed = true
    end
    nothing
end
