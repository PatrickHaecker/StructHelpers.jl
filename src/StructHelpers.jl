module StructHelpers

export @batteries
export @battery
export @enumbatteries
export @enumbattery

import ConstructionBase: getproperties, constructorof, setproperties

# Module aliases used in macro instead of gensyms
# if we would use gensym, this would confuse Revise
const SH = Symbol("#StructHelpers0x6b71ed784697c19c") # a gensym causes Revise.jl issues
const ST = Symbol("#StructTypes0xcf319831da055023") # a gensym causes Revise.jl issues

"""
    hash_eq_as(obj)

This allows to fine tune the behavior or `hash`, `==` and `isequal` for structs decorated by [`@batteries`](@ref).
For instances the generated `isequal` method looks like this:
```julia
function Base.isequal(o1::T, o2::T)
    proxy1 = StructHelpers.hash_eq_as(o1)
    proxy2 = StructHelpers.hash_eq_as(o2)
    isequal(proxy1, proxy2)
end
```
Overloading `hash_eq_as` is useful for instance if you want to skip certain fields
of `obj` or handle them in a special way.
"""
function hash_eq_as(obj)
    # it would be better to just use getproperties
    # but this would cause hashed to change, which we want to
    # keep backwards compatible for now.
    #
    # TODO: Change to getproperties once we want to make a hash breaking change
    Tuple(getproperties(obj))
end

"""
    has_batteries(T::Type)::Bool

Check if `@batteries` or `@enumbatteries` was applied to `T`.
"""
function has_batteries(::Type)::Bool
    false
end

@inline function structural_eq(o1, o2)
    getproperties(o1) == getproperties(o2)
end
@inline function structural_isequal(o1, o2)
    isequal(getproperties(o1), getproperties(o2))
end

function start_hash(o, h, typesalt::Nothing)
    Base.hash(typeof(o), h)
end
function start_hash(o, h, typesalt)
    Base.hash(typesalt, h)
end

@inline function structural_hash(o, h::UInt, typesalt=nothing)::UInt
    h = start_hash(o, h, typesalt)
    nt = Tuple(getproperties(o))
    Base.hash(nt, h)
end
"""
    kwshow(io::IO, o)

Show `o` as `T(f1 = v1, f2 = v2, ...)`, listing every field as a keyword
argument. The output is recreatable via the keyword constructor (see
[`@batteries`](@ref) with `kwconstructor=true`).

For a representation that picks the shortest constructor call and omits
default values, see [`showrepr`](@ref).
"""
function kwshow(io::IO, o)
    print(io, typeof(o))
    show(io, getproperties(o))
end

"""
    showrepr(io::IO, o)

Show `o` using a heuristically short string representation that recreates `o`,
chosen among the constructors of `typeof(o)`. Equality with a candidate
reconstruction is checked via [`repr_eq`](@ref).

Trailing fields whose values match a default — be it from a positional default
(`T(a, b=2) = ...`) or a keyword constructor (e.g. via `Base.@kwdef`) — are
omitted. The result is not guaranteed to be globally shortest; see
[`constructor_repr`](@ref) for the search strategy.
"""
function showrepr(io::IO, o)
    print(io, constructor_repr(o))
end

"""
    repr_eq(a, b)::Bool

Test whether `a` and `b` are equal in a sense suitable for checking that a
candidate constructor call recreates an object faithfully enough for
`show`/`repr` round-tripping.

Returns `true` iff `a == b` (resolving to `true`) **or** `isequal(a, b)`.

Both predicates are used because each one alone would reject legitimate
reconstructions:

* `==` returns `false` for `NaN == NaN`, while `isequal(NaN, NaN)` is `true`.
  Without the `isequal` fallback, a struct containing `NaN` could never be
  recognized as recreated.
* `isequal(0.0, -0.0)` is `false`, but `0.0 == -0.0` is `true`. A constructor
  that normalizes `-0.0` to `0.0`, or a type with a custom `==` (e.g. via
  [`@batteries`](@ref) or [`hash_eq_as`](@ref)), would be rejected if only
  `isequal` were used.

`==` may also return non-`Bool` values (e.g. `missing`, or three-valued
logic from user-defined types). The `=== true` guard rejects those cleanly,
so they fall through to `isequal` instead of throwing in a boolean context.
"""
@inline repr_eq(a, b) = (a == b) === true || isequal(a, b)

# Internal helper: return a value that prints shorter than `v` and is plausibly
# equivalent under typical constructors, or `nothing` if no such substitution
# is known. Each candidate is verified per-field by `constructor_repr` before
# being accepted, so methods here can be liberal — false positives are caught
# at the call site.
#
#   * `Unsigned`: `0x000000000000002a` → `42` via `signed(widen(v))`.
#   * `AbstractFloat`: whole-valued, finite, non-`-0.0` floats render as
#     `2.0` (or `2.0f0`); `Integer(v)` drops the suffix.
#   * `Rational`: `2//1` → `2`.
#   * `Complex`: `2 + 0im` → `2`.
shorter_alt(v) = nothing
shorter_alt(v::Unsigned) = signed(widen(v))
function shorter_alt(v::AbstractFloat)
    (isfinite(v) && v == trunc(v) && !(iszero(v) && signbit(v))) || return nothing
    try
        return Integer(v)
    catch
        return nothing
    end
end
shorter_alt(v::Rational) = isone(denominator(v)) ? numerator(v) : nothing
shorter_alt(v::Complex) = iszero(imag(v)) ? real(v) : nothing

# Internal helper: replace `coll[key]` with `shorter_alt(coll[key])` if doing
# so produces a strictly shorter `repr` AND `trycall()` still returns true
# afterwards. Otherwise leave `coll` unchanged. Works on both `Vector` and
# `Dict` (any container supporting `getindex`/`setindex!`).
function try_shorten!(coll, key, trycall)
    old = coll[key]
    alt = shorter_alt(old)
    alt === nothing && return
    length(repr(alt)) < length(repr(old)) || return
    coll[key] = alt
    trycall() || (coll[key] = old)
    return
end

"""
    constructor_repr(o)::String

Return a short string of the form `T(...)` that, when parsed and evaluated,
recreates `o` (according to [`repr_eq`](@ref)).

All constructors of `T = typeof(o)` are considered — positional, keyword,
and mixed — and trailing fields whose values match a default are omitted.
If no constructor recreates `o`, falls back to a non-executable
`T(field = value, ...)` rendering.

The result is heuristic and not guaranteed to be the globally shortest valid
representation: for each constructor a single greedy pass eliminates kwargs
whose defaults match, then a greedy pass substitutes shorter literal forms
for individual fields (e.g. unsigned hex → decimal, whole-valued floats →
integers, `2//1` → `2`, `2 + 0im` → `2`). The shortest candidate produced
this way is returned.
"""
function constructor_repr(o)
    T = typeof(o)
    fnames = fieldnames(T)
    nf = length(fnames)

    # Each entry is a candidate string that, when parsed and evaluated, would
    # reconstruct `o` (according to `repr_eq`). At the end we pick the
    # shortest one.
    candidates = String[]
    seen_strings = Set{String}()

    # ---- Probe every constructor uniformly -----------------------------
    #
    # For each method `m` of `T` we try a call of the shape
    #
    #     T(o.f1, ..., o.fnp; k1 = o.k1, ..., kn = o.kn)
    #
    # where `np = m.nargs - 1` is the positional arity of `m` and `k1..kn`
    # are the kwargs declared by `m` that happen to share a name with a
    # field of `T`. Then we greedily drop each such kwarg whose default
    # already matches `o`'s value, leaving the shortest call that still
    # recreates `o` according to `repr_eq`.
    #
    # This handles positional-only, keyword-only, and hybrid constructors
    # uniformly:
    #
    #   * Positional defaults like `T(a, b=2) = T(a, b)` show up as
    #     separate methods with smaller `np`, so the method-iteration
    #     enumerates them naturally.
    #   * `Base.@kwdef` synthesizes both a positional inner constructor
    #     and a keyword outer constructor; both contribute candidates and
    #     we keep the shortest.
    #   * Hybrid `T(a, b; c=1)` is rendered as `T(a, b)` when `c == 1`
    #     and `T(a, b, c = ...)` otherwise.
    for m in methods(T)
        # Skip vararg methods (`T(args...)`): we don't know how many of
        # `o`'s fields to splat to recreate it.
        m.isva && continue
        # `m.nargs` counts the function itself (the `Type{T}` slot) plus
        # positional arguments, hence the `- 1`.
        np = m.nargs - 1
        np > nf && continue
        # Only kwargs that map to a field can be filled from `o`; others
        # are left at their default. Note: `Base.kwarg_decl` is internal
        # (not part of Julia's public API), but it is the only known way
        # to introspect kwargs of a method.
        kws = Base.kwarg_decl(m)
        relevant_kws = kws ∩ fnames

        # `keep_kws` is only ever rebound (never mutated in place), so it
        # can safely alias `relevant_kws` initially.
        keep_kws = relevant_kws

        # Positional prefix as a mutable vector — the literal-shortening
        # pass below writes substituted values back into it.
        pos_vals = Any[getfield(o, i) for i in 1:np]

        # Try `T(pos_vals...; kws...)` and report whether it recreates `o`.
        # `T(...)` may legitimately throw (wrong types, custom constructor
        # invariants, …); such a candidate is simply dropped.
        recreates(kws) = try
            repr_eq(T(pos_vals...; (k => getfield(o, k) for k in kws)...), o)
        catch
            false
        end

        # Initial probe: full positional prefix + all relevant kwargs.
        recreates(keep_kws) || continue

        # Greedy elimination: drop each kwarg whose default already matches.
        # Independent per kwarg, so a single forward pass suffices.
        for k in relevant_kws
            trial = filter(!isequal(k), keep_kws)
            recreates(trial) && (keep_kws = trial)
        end

        # Greedy literal-shortening substitution: try to render each field
        # value with a shorter literal (see `shorter_alt`) when the
        # constructor still accepts it. Each substitution is verified
        # per-field via `T(...)`: a candidate is accepted only when it
        # still recreates `o` AND when `repr(alt)` is actually shorter.
        kw_vals = Dict{Symbol,Any}(k => getfield(o, k) for k in keep_kws)
        trycall() = try
            repr_eq(T(pos_vals...; (k => kw_vals[k] for k in keep_kws)...), o)
        catch
            false
        end
        for i in 1:np;     try_shorten!(pos_vals, i, trycall); end
        for k in keep_kws; try_shorten!(kw_vals,  k, trycall); end

        # Format the call as `T(pos...; kws...)` into a string.
        buf = IOBuffer()
        print(buf, T, "(")
        sep = false
        for i in 1:np
            sep && print(buf, ", "); sep = true
            show(buf, pos_vals[i])
        end
        for k in keep_kws
            sep && print(buf, ", "); sep = true
            print(buf, k, " = ")
            show(buf, kw_vals[k])
        end
        print(buf, ")")
        # Deduplicate identical printed forms produced by different methods
        # (e.g. the positional and keyword constructors synthesized by
        # `Base.@kwdef` for a fully-default object).
        s = String(take!(buf))
        if s ∉ seen_strings
            push!(seen_strings, s)
            push!(candidates, s)
        end
    end

    # ---- Fallback ------------------------------------------------------
    #
    # No constructor we tried recreated `o`. This can happen e.g. when the
    # only available constructor mutates state, depends on global context,
    # or rejects the exact field values we hold. Fall back to a
    # named-tuple-style rendering, which is informative even though it
    # isn't directly executable.
    if isempty(candidates)
        buf = IOBuffer()
        print(buf, T)
        show(buf, getproperties(o))
        return String(take!(buf))
    end
    return candidates[argmin(map(length, candidates))]
end

function def_getproperties(T, propertynames)
    body = Expr(:tuple)
    for pname in propertynames
        ex = :($pname = o.$pname)
        push!(body.args, ex)
    end
    :($SH.getproperties(o::$T) = $body)
end

function def_selfconstructor(T)
    :($T(self::$T) = self)
end

function def_kwconstructor(T, propertynames)
    call = Expr(:call, T, Expr(:parameters, propertynames...))
    ret = :($call = $T($(propertynames...)))
    ret
end

const BATTERIES_DEFAULTS = (
    eq            = true,
    isequal       = true,
    hash          = true ,
    kwconstructor = false,
    selfconstructor = true,
    kwshow        = false,
    showrepr      = false,
    getproperties = true ,
    constructorof = true ,
    typesalt      = nothing,
    StructTypes   = false,
)

const BATTERIES_DOCSTRINGS = (
    eq            = "Define `Base.(==)` structurally.",
    isequal       = "Define `Base.isequal` structurally.",
    hash          = "Define `Base.hash` structurally.",
    kwconstructor = "Add a keyword constructor.",
    selfconstructor = "Add a constructor of the form `T(self::T) = self`",
    kwshow        = "Overload `Base.show` to print every field as a keyword argument: `T(f1 = v1, f2 = v2, ...)`.",
    showrepr      = "Overload `Base.show` to print a heuristically short constructor call that recreates the object, omitting default values. Mutually exclusive with `kwshow`.",
    getproperties = "Overload `ConstructionBase.getproperties`.",
    constructorof = "Overload `ConstructionBase.constructorof`.",
    typesalt      = "Only used if `hash=true`. In this case the `hash` will be purely computed from `typesalt` and `hash_eq_as(obj)`. The type `T` will not be used otherwise. This makes the hash more likely to stay constant, when executing on a different machine or julia version",
    StructTypes   = "Overload `StructTypes.StructType` to be `Struct()`. Needs the `StructTypes.jl` package to be installed.",
)

if (keys(BATTERIES_DEFAULTS) != keys(BATTERIES_DOCSTRINGS))
    error("""
          keys(BATTERIES_DEFAULTS) == key(BATTERIES_DOCSTRINGS) must hold.
          Got:
          keys(BATTERIES_DEFAULTS) = $(keys(BATTERIES_DEFAULTS))
          keys(BATTERIES_DOCSTRINGS) = $(keys(BATTERIES_DOCSTRINGS))
    """)
end
@assert keys(BATTERIES_DEFAULTS) == keys(BATTERIES_DOCSTRINGS)

function doc_batteries_options()
    lines = map(propertynames(BATTERIES_DEFAULTS)) do key
        "* **$key** = $(BATTERIES_DEFAULTS[key]):\n $(BATTERIES_DOCSTRINGS[key])"
    end
    join(lines, "\n")
end

const BATTERIES_ALLOWED_KW = keys(BATTERIES_DEFAULTS)

# Same shape as `BATTERIES_DEFAULTS`, but with every Bool flipped to `false`
# and `typesalt` left at `nothing`. Used as the base nametuple for the
# `@battery` macro, where the user opts in to each desired battery
# explicitly. Derived programmatically so it stays in sync if
# `BATTERIES_DEFAULTS` ever gains a new option.
const BATTERIES_NONE = (;
    (k => (v isa Bool ? false : v) for (k, v) in pairs(BATTERIES_DEFAULTS))...
)
@assert keys(BATTERIES_NONE) == keys(BATTERIES_DEFAULTS)

"""

    @batteries T [options]

Automatically derive several methods for type `T`.

# Example
```julia
struct S
    a
    b
end

@batteries S
@batteries S hash=false # don't overload `Base.hash`
@batteries S kwconstructor=true # add a keyword constructor
@batteries S kwconstructor      # bare symbol is shorthand for `kwconstructor=true`
```

Supported options and defaults are:

$(doc_batteries_options())

See also [`@battery`](@ref) for an opt-in variant that derives only the
listed batteries instead of starting from the defaults, and
[`hash_eq_as`](@ref).
"""
macro batteries(T, kw...)
    def_batteries(__module__, T, kw, BATTERIES_DEFAULTS) |> esc
end

"""

    @battery T [options]

Like [`@batteries`](@ref) but with every default flipped to `false`: only
the batteries the user lists explicitly are derived. The bare-flag
shorthand makes call sites read as a checklist of behaviors to install.

# Example
```julia
struct S
    a
    b
end

@battery S kwconstructor       # only define the keyword constructor
@battery S eq isequal hash     # only structural ==, isequal, hash
@battery S hash typesalt=0xab  # only define hash, with stable typesalt
```

Supported options are the same as for [`@batteries`](@ref); only the
defaults differ (every Bool defaults to `false`, `typesalt` to `nothing`).
"""
macro battery(T, kw...)
    def_batteries(__module__, T, kw, BATTERIES_NONE) |> esc
end

# Shared codegen for `@batteries` / `@battery`. The two macros differ only
# in `base`: `BATTERIES_DEFAULTS` (most batteries on) vs `BATTERIES_NONE`
# (everything off). The same validation and emission logic is used in both
# cases.
function def_batteries(__module__, T, kw, base)
    nt = parse_all_macro_kw(kw)
    for (pname, val) in pairs(nt)
        if !(pname in propertynames(BATTERIES_DEFAULTS))
            error("""
                Unsupported keyword.
                Offending Keyword: $pname
                allowed: $BATTERIES_ALLOWED_KW
                Got: $nt
            """)
        end
        if pname == :typesalt
            check_typesalt(val)
        elseif val isa Bool
            # pass
        else
            error("""
                Bad keyword argument value:
                Got: $nt
                Offending Keyword: $pname
                Offending value  : $(repr(val))
            """)
        end
    end
    nt = merge(base, nt)
    ret = quote end

    push!(ret.args, :(import StructHelpers as $SH))
    need_fieldnames = nt.kwconstructor || nt.getproperties
    if need_fieldnames
        fieldnames = Base.fieldnames(Base.eval(__module__, T))
    end
    need_StructTypes = nt.StructTypes
    if need_StructTypes
        push!(ret.args, :(import StructTypes as $ST))
    end
    if nt.hash
        def = :(function Base.hash(o::$T, h::UInt)
            h = ($start_hash)(o, h, $(nt.typesalt))
            proxy = ($hash_eq_as)(o)
            Base.hash(proxy, h)
        end
        )
        push!(ret.args, def)
    end
    if nt.eq
        def = :(function Base.:(==)(o1::$T, o2::$T)
            ($hash_eq_as)(o1) == ($hash_eq_as)(o2)
        end
        )
        push!(ret.args, def)
    end
    if nt.isequal
        def = :(function Base.isequal(o1::$T, o2::$T)
            isequal($hash_eq_as(o1), $hash_eq_as(o2))
        end
        )
        push!(ret.args, def)
    end
    if nt.kwshow && nt.showrepr
        error("`kwshow` and `showrepr` are mutually exclusive; please pick at most one.")
    end
    if nt.kwshow
        def = :(Base.show(io::IO, o::$T) = $(kwshow)(io, o))
        push!(ret.args, def)
    end
    if nt.showrepr
        def = :(Base.show(io::IO, o::$T) = $(showrepr)(io, o))
        push!(ret.args, def)
    end
    if nt.getproperties
        def = def_getproperties(T, fieldnames)
        push!(ret.args, def)
    end
    if nt.constructorof
        def = :($SH.constructorof(::Type{<:$T}) = $T)
        push!(ret.args, def)
    end
    if nt.kwconstructor
        def = def_kwconstructor(T, fieldnames)
        push!(ret.args, def)
    end
    if nt.selfconstructor
        def = def_selfconstructor(T)
        push!(ret.args, def)
    end
    if nt.StructTypes
        def = :($ST.StructType(::Type{<:$T}) = $ST.Struct())
        push!(ret.args, def)
    end
    push!(ret.args, def_has_batteries(T))
    return ret
end

function def_has_batteries(T)
    :(
        function $(SH).has_batteries(::Type{<:$T})::Bool
            true
        end
    )
end

function check_typesalt(typesalt)
    if !(typesalt isa Union{Nothing,Integer})
        error(
            """
            `typesalt` must be literally `nothing` or an unsigned integer. Got:
            typesalt = $(repr(typesalt))::$(typeof(typesalt))
            """
        )
    end
end

function error_parse_macro_kw(kw; comment=nothing)
    msg = """
    Expected a keyword argument of the form name = value.
    Got $(kw) instead.
    """
    if comment !== nothing
        msg = msg*comment
    end
    error(msg)
end
function parse_single_macro_kw(kw)
    # Bare-symbol shorthand: `flag` is sugar for `flag=true`. Lets users write
    # `@batteries T kwconstructor` instead of `@batteries T kwconstructor=true`.
    # The resulting `flag => true` is then validated by the macro itself, so
    # bare symbols that don't name a Bool option (e.g. `typesalt`) still
    # produce the standard "Bad keyword argument value" error.
    kw isa Symbol && return (kw => true)
    Meta.isexpr(kw, Symbol("=")) || error_parse_macro_kw(kw)
    length(kw.args) == 2 || error_parse_macro_kw(kw)
    key, val = kw.args
    key isa Symbol || error_parse_macro_kw(kw, comment="key = $key must be a symbol")
    (key => val)
end
function parse_all_macro_kw(kw)
    pairs =  map(parse_single_macro_kw, kw)
    if !(allunique(map(first, pairs)))
        error(
            """
            Keywords must be unique. Got:
            $(kw)
            """
        )
    end
    (;pairs...)
end

################################################################################
#### enum
################################################################################
function ifelsechain(
        cond_code_pairs,
        rest
    )
    if length(cond_code_pairs) == 0
        return rest
    elseif length(cond_code_pairs) == 1
        cond, code = only(cond_code_pairs)
        Expr(:if, cond, code, rest)
    else
        cond, code = cond_code_pairs[end]
        ifelsechain(
            cond_code_pairs[begin:end-1],
            Expr(:elseif, cond, code, rest),
        )
    end
end

function enum_from_string end
function enum_from_symbol end
function string_from_enum(x)::String
    string_from_enum_generic(x)
end
function string_from_enum_generic(x)::String
    string(x)
end

function symbol_from_enum(x)::Symbol
    symbol_from_enum_generic(x)
end
function symbol_from_enum_generic(x)::Symbol
    Symbol(string_from_enum_generic(x))
end

function def_enum_from_string(T)::Expr
    body = def_enum_from_string_or_symbol_body(string_from_enum, T)
    :(
      function $SH.enum_from_string(::Type{$T}, s::String)::$T
          $body
      end
     )
end
function def_enum_from_symbol(T)::Expr
    body = def_enum_from_string_or_symbol_body(QuoteNode∘symbol_from_enum, T)
    :(
      function $SH.enum_from_symbol(::Type{$T}, s::Symbol)::$T
          $body
      end
     )
end

@noinline function throw_no_matching_instance(f,T,s)
    msg = """
    Cannot instaniate enum `T` from `s`. Got:
    s = $(repr(s))
    T = $(T)
    allowed values for s = $(map(f, instances(T)))
    """
    throw(ArgumentError(msg))
end

function def_symbol_or_string_from_enum_body(s_from_enum_generic, T)::Expr
    default = :($s_from_enum_generic(obj))
    matcharms = [
        :(obj === $inst) => QuoteNode(s_from_enum_generic(inst)) for inst in instances(T)
                ]
    ifelsechain(matcharms, default)
end

function def_symbol_from_enum(T)::Expr
    body = def_symbol_or_string_from_enum_body(symbol_from_enum_generic, T)
    :(
      function $SH.symbol_from_enum(obj::$T)::Symbol
          $body
      end
     )
end

function def_string_from_enum(T)::Expr
    body = def_symbol_or_string_from_enum_body(string_from_enum_generic, T)
    :(
      function $SH.string_from_enum(obj::$T)::String
          $body
      end
     )
end

function def_enum_from_string_or_symbol_body(f,T)
    err = :($throw_no_matching_instance($f,$T,s))
    matcharms = [
        :(s === $(f(inst))) => inst for inst in instances(T)
    ]
    ifelsechain(matcharms, err)
end

const ENUM_BATTERIES_DEFAULTS = (
    string_conversion = false,
    symbol_conversion = false,
    selfconstructor   = BATTERIES_DEFAULTS.selfconstructor,
    hash              = false,
    typesalt          = BATTERIES_DEFAULTS.typesalt,
)

const ENUM_BATTERIES_DOCSTRINGS = (
    string_conversion = "Add `convert(MyEnum, ::String)`, `MyEnum(::String)`, `convert(String, ::MyEnum)` and `String(::MyEnum)`",
    symbol_conversion = "Add `convert(MyEnum, ::Symbol)`, `MyEnum(::Symbol)`, `convert(Symbol, ::MyEnum)` and `Symbol(::MyEnum)`",
    selfconstructor   = BATTERIES_DOCSTRINGS.selfconstructor,
    hash              = BATTERIES_DOCSTRINGS.hash,
    typesalt          = BATTERIES_DOCSTRINGS.typesalt,
)

if (keys(ENUM_BATTERIES_DEFAULTS) != keys(ENUM_BATTERIES_DOCSTRINGS))
    error("""
          keys(ENUM_BATTERIES_DEFAULTS) == key(ENUM_BATTERIES_DOCSTRINGS) must hold.
          Got:
          keys(ENUM_BATTERIES_DEFAULTS) = $(keys(ENUM_BATTERIES_DEFAULTS))
          keys(ENUM_BATTERIES_DOCSTRINGS) = $(keys(ENUM_BATTERIES_DOCSTRINGS))
    """)
end
@assert keys(ENUM_BATTERIES_DEFAULTS) == keys(ENUM_BATTERIES_DOCSTRINGS)

function doc_enum_batteries_options()
    lines = map(propertynames(ENUM_BATTERIES_DEFAULTS)) do key
        "* **$key** = $(ENUM_BATTERIES_DEFAULTS[key]):\n $(ENUM_BATTERIES_DOCSTRINGS[key])"
    end
    join(lines, "\n")
end

const ENUM_BATTERIES_ALLOWED_KW = keys(ENUM_BATTERIES_DEFAULTS)

# Same shape as `ENUM_BATTERIES_DEFAULTS`, but with every Bool flipped to
# `false` and `typesalt` left at `nothing`. Used as the base nametuple for
# the `@enumbattery` macro. Derived programmatically so it stays in sync
# if `ENUM_BATTERIES_DEFAULTS` ever gains a new option.
const ENUM_BATTERIES_NONE = (;
    (k => (v isa Bool ? false : v) for (k, v) in pairs(ENUM_BATTERIES_DEFAULTS))...
)
@assert keys(ENUM_BATTERIES_NONE) == keys(ENUM_BATTERIES_DEFAULTS)

"""

    @enumbatteries T [options]

Automatically derive several methods for Enum type `T`.

# Example
```julia
@enum Color Red Blue Yellow
@enumbatteries Color
@enumbatteries Color hash=false # don't overload `Base.hash`
@enumbatteries Color symbol_conversion=true # allow convert(Color, :Blue), Color(:Blue), convert(Symbol, Blue), Symbol(Blue)
@enumbatteries Color symbol_conversion      # bare symbol is shorthand for `symbol_conversion=true`
```

Supported options and defaults are:

$(doc_enum_batteries_options())

See also [`@enumbattery`](@ref) for an opt-in variant that derives only
the listed batteries instead of starting from the defaults.
"""
macro enumbatteries(T, kw...)
    def_enumbatteries(__module__, T, kw, ENUM_BATTERIES_DEFAULTS) |> esc
end

"""

    @enumbattery T [options]

Like [`@enumbatteries`](@ref) but with every default flipped to `false`:
only the batteries the user lists explicitly are derived. The
`enum_from_string` / `enum_from_symbol` / `string_from_enum` /
`symbol_from_enum` methods are always defined (they have no opt-out in
`@enumbatteries` either).

# Example
```julia
@enum Color Red Blue Yellow
@enumbattery Color symbol_conversion          # only the symbol-conversion batteries
@enumbattery Color hash typesalt=0xab         # only stable hash
```
"""
macro enumbattery(T, kw...)
    def_enumbatteries(__module__, T, kw, ENUM_BATTERIES_NONE) |> esc
end

# Shared codegen for `@enumbatteries` / `@enumbattery`. The two macros
# differ only in `base`: `ENUM_BATTERIES_DEFAULTS` (most batteries on) vs
# `ENUM_BATTERIES_NONE` (everything off, except the always-on
# `enum_from_*` / `*_from_enum` methods).
function def_enumbatteries(__module__, T, kw, base)
    nt = parse_all_macro_kw(kw)
    for (pname, val) in pairs(nt)
        if !(pname in propertynames(ENUM_BATTERIES_DEFAULTS))
            error("""
                Unsupported keyword.
                Offending Keyword: $pname
                allowed: $ENUM_BATTERIES_ALLOWED_KW
                Got: $nt
            """)
        end
        if pname == :typesalt
            check_typesalt(val)
        elseif val isa Bool
            # pass
        else
            error("""
                Bad keyword argument value:
                Got: $nt
                Offending Keyword: $pname
                Offending value  : $(repr(val))
            """)
        end
    end
    # `typesalt` only makes sense with `hash=true`. If the user passed
    # `typesalt` without `hash`, infer `hash=true` so the salt isn't
    # silently ignored. Explicit `hash=false typesalt=...` still wins.
    nt = merge(base, (; hash = haskey(nt, :typesalt) || base.hash), nt)
    TT = Base.eval(__module__, T)::Type
    ret = quote end

    push!(ret.args, :(import StructHelpers as $SH))
    push!(ret.args, def_enum_from_symbol(TT))
    push!(ret.args, def_enum_from_string(TT))
    push!(ret.args, def_symbol_from_enum(TT))
    push!(ret.args, def_string_from_enum(TT))
    if nt.string_conversion
        ex1 = :(Base.convert(::Type{$TT}, s::AbstractString) = $SH.enum_from_string($TT, String(s)))
        ex2 = :($T(s::AbstractString) = $SH.enum_from_string($TT, String(s)))
        ex3 = :(Base.convert(::Type{String}, x::$T) = $SH.string_from_enum(x))
        ex4 = :(Base.String(x::$T) = $SH.string_from_enum(x))
        push!(ret.args, ex1, ex2, ex3, ex4)
    end
    if nt.symbol_conversion
        ex1 = :(Base.convert(::Type{$T}, s::Symbol) = $SH.enum_from_symbol($TT, Symbol(s)))
        ex2 = :($T(s::Symbol) = $SH.enum_from_symbol($TT, Symbol(s)))
        ex3 = :(Base.convert(::Type{Symbol}, x::$T) = $SH.symbol_from_enum(x))
        ex4 = :(Base.Symbol(x::$T) = $SH.symbol_from_enum(x))
        push!(ret.args, ex1, ex2, ex3, ex4)
    end
    if nt.selfconstructor
        def = def_selfconstructor(T)
        push!(ret.args, def)
    end
    if nt.hash
        def = :(function Base.hash(o::$T, h::UInt)
            h = ($start_hash)(o, h, $(nt.typesalt))
            Base.hash(Integer(o), h)
        end
        )
        push!(ret.args, def)
    end
    push!(ret.args, def_has_batteries(T))
    return ret
end

end #module
