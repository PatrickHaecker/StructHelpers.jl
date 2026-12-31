using StructHelpers: @batteries, @battery, StructHelpers, @enumbatteries, @enumbattery
const SH = StructHelpers
using Test

struct SVanilla
    a
    b
end
struct SBatteries
    a
    b
end
@batteries SBatteries
struct SNoHash
    a
    b
end
@batteries SNoHash hash=false
struct Skw
    a
    b
end
@batteries Skw kwconstructor=true kwshow=true

struct Empty1 end
struct Empty2 end
@batteries Empty1
@batteries Empty2

struct Salt1 end
struct Salt1b end
struct Salt2 end
@batteries Salt1 typesalt = 1
@batteries Salt1b typesalt = 1
@batteries Salt2 typesalt = 2
struct NoSalt end
@batteries NoSalt

struct SaltABC; a;b;c end
@batteries SaltABC typesalt = 1

struct SErrors;a;b;c;end

struct NoSelfCtor; a; end
struct WithSelfCtor; a; end
@batteries NoSelfCtor selfconstructor=false
@batteries WithSelfCtor selfconstructor=true

struct SNoIsEqual; a; end
@batteries SNoIsEqual isequal=false

# Bare-flag sugar: `flag` ≡ `flag=true`, mixable with `flag=value`.
struct SBare; a; b; end
@batteries SBare kwconstructor kwshow hash=false

@testset "@batteries" begin
    @test SBatteries(1,2) == SBatteries(1,2)
    @test SBatteries(1,[]) == SBatteries(1,[])
    @test Skw(1,[]) == Skw(1,[])
    @test SNoHash(1,[]) == SNoHash(1,[])
    @test SVanilla(1,[]) != SVanilla(1,[])
    @test SH.has_batteries(SBatteries)
    @test !SH.has_batteries(SVanilla)
    @test !SH.has_batteries(Tuple)

    @test isequal(SBatteries(NaN, 1), SBatteries(NaN, 1))
    @test !isequal(SBatteries(1, 1), SBatteries(NaN, 1))
    @test !isequal(SBatteries(NaN, 1), SBatteries(NaN, 2))
    @test SBatteries(NaN, 1) != SBatteries(NaN, 1)
    @test !isequal(SNoIsEqual(NaN), SNoIsEqual(NaN))
    @test isequal(SNoIsEqual(1), SNoIsEqual(1))
    @test SBatteries(2,1) != SBatteries(1,2)
    @test Skw(2,1) != Skw(1,2)
    @test SNoHash(2,1) != SNoHash(1,2)

    @test hash(SBatteries(1,[])) == hash(SBatteries(1,[]))
    @test hash(SVanilla(1,[])) != hash(SVanilla(1,[]))
    @test hash(SNoHash(1,[])) != hash(SNoHash(1,[]))

    @test hash(SBatteries(2,[])) != hash(SBatteries(1,[]))
    @test hash(SNoHash(2,[])) != hash(SNoHash(1,[]))
    @test hash(Skw(2,[])) != hash(Skw(1,[]))

    @test SH.getproperties(SBatteries(1,2)) === (a=1, b=2)
    @test SH.setproperties(SBatteries(1,2), (a=10, b=20)) === SBatteries(10, 20)

    @test Skw(a=1, b=2) === Skw(1,2)
    @test_throws MethodError SBatteries(a=1, b=2)

    s = sprint(show, Skw(a=1, b=2))
    @test s == "Skw(a = 1, b = 2)"

    s = sprint(show, SBatteries(1,2))
    @test !occursin("=", s)

    @test Empty1() !== Empty2()
    @test Empty1() != Empty2()
    @test hash(Empty1()) != hash(Empty2())

    if VERSION >= v"1.8"
        @test_throws "Bad keyword argument value:" @macroexpand @batteries  SErrors kwconstructor="true"
        @test_throws "Unsupported keyword" @macroexpand @batteries SErrors kwconstructor=true nonsense=true
        # Bare symbol is now sugar for `=true`, so an unknown bare flag fails
        # as an unsupported keyword rather than as a parse error.
        @test_throws "Unsupported keyword" @macroexpand @batteries SErrors nonsense
    else
        @test_throws Exception @macroexpand @batteries  SErrors kwconstructor="true"
        @test_throws Exception @macroexpand @batteries SErrors kwconstructor=true nonsense=true
        @test_throws Exception @macroexpand @batteries SErrors nonsense
    end

    @testset "bare-flag sugar" begin
        # Bare flag works as a substitute for `=true` and is freely mixable
        # with explicit `=` assignments.
        @test SBare(a=1, b=2) == SBare(1, 2)            # kwconstructor enabled
        @test sprint(show, SBare(1, 2)) == "SBare(a = 1, b = 2)"  # kwshow enabled
    end


    @testset "typesalt" begin
        @test hash(Salt1()) === hash(Salt1b())
        @test hash(Salt1()) != hash(NoSalt())
        @test hash(Salt1()) != hash(Salt2())

        # The contract for `typesalt = N` is
        #   hash(o, h) == hash(hash_eq_as(o), hash(N, h))
        # which (by design) excludes the type identity itself. We check
        # this contract directly; pinning literal hash values would be
        # fragile because `hash(::Tuple, ::UInt)` is not stable across
        # Julia versions. We pass an explicit seed `h` so the check does
        # not depend on `hash(x)`'s no-arg default (which changed in
        # Julia 1.11+ to use a randomized initial seed).
        let h = UInt(0)
            @test hash(Salt1(), h) === hash((), hash(1, h))
            @test hash(Salt2(), h) === hash((), hash(2, h))

            @test hash(SaltABC(1  , 2  , 3 ), h) === hash((1,  2,  3 ), hash(1, h))
            @test hash(SaltABC(10 , 2  , 3 ), h) === hash((10, 2,  3 ), hash(1, h))
            @test hash(SaltABC(10 , 20 , 3 ), h) === hash((10, 20, 3 ), hash(1, h))
            @test hash(SaltABC(10 , 20 , 30), h) === hash((10, 20, 30), hash(1, h))
        end
    end

    @test WithSelfCtor(WithSelfCtor(1)) === WithSelfCtor(1)
    @test NoSelfCtor(NoSelfCtor(1)) != NoSelfCtor(1)
    @test NoSelfCtor(NoSelfCtor(1)) isa NoSelfCtor
    @test NoSelfCtor(NoSelfCtor(1)).a === NoSelfCtor(1)
end

# `@battery T ...`: opt-in variant where every default is `false`. Only
# the listed batteries are derived; nothing else.
struct BatOnlyKwconstructor; a; b; end
@battery BatOnlyKwconstructor kwconstructor

struct BatOnlyEqIsequal; a; end
@battery BatOnlyEqIsequal eq isequal

struct BatOnlyHash; a; end
@battery BatOnlyHash hash typesalt=0xabcdef0123456789

struct BatNothing; a; end
@battery BatNothing  # legal: derives only `has_batteries`

@testset "@battery" begin
    # `kwconstructor` enabled, but no `==`, `isequal`, `hash`,
    # `getproperties`, `constructorof`, `selfconstructor`.
    @test BatOnlyKwconstructor(a=1, b=2).a == 1
    # No structural ==: two structurally equal objects compare false (===),
    # but the default Julia `==` on structs (egal-by-fields for immutables)
    # may still return true. We assert the *macro* didn't define one by
    # checking that `Base.:(==)(::T,::T)` is the generic fallback method,
    # i.e. that no method was added with both args ::BatOnlyKwconstructor.
    @test !any(methods(==, (BatOnlyKwconstructor, BatOnlyKwconstructor))) do m
        m.sig === Tuple{typeof(==), BatOnlyKwconstructor, BatOnlyKwconstructor}
    end
    # No selfconstructor: outer-of-outer wraps rather than passes through.
    @test BatOnlyKwconstructor(BatOnlyKwconstructor(1, 2), 3).a isa BatOnlyKwconstructor

    # `eq` and `isequal` enabled; `hash` is NOT — verify by checking that
    # no specialized `Base.hash(::T, ::UInt)` method exists.
    @test BatOnlyEqIsequal(1) == BatOnlyEqIsequal(1)
    @test isequal(BatOnlyEqIsequal(1), BatOnlyEqIsequal(1))
    @test !any(methods(hash, (BatOnlyEqIsequal, UInt))) do m
        m.sig === Tuple{typeof(hash), BatOnlyEqIsequal, UInt}
    end

    # `hash` + `typesalt` works in subset mode without auto-enabling
    # anything else.
    h = 0x123456789abcdef0
    @test hash(BatOnlyHash(7), h) == hash((7,), hash(0xabcdef0123456789, h))

    # `@battery T` with no flags is legal (only `has_batteries` is set).
    @test StructHelpers.has_batteries(BatNothing)

    # `@battery` rejects unknown keywords just like `@batteries`.
    if VERSION >= v"1.8"
        @test_throws "Unsupported keyword" @macroexpand @battery BatNothing nonsense
        @test_throws "Bad keyword argument value" @macroexpand @battery BatNothing kwshow="true"
    end
end

Base.@kwdef struct SDefaults
    a = 1
    b = 2
    c = 3
end
@batteries SDefaults showrepr=true

Base.@kwdef struct SDefaultsKw
    a = 1
    b = 2
end
@batteries SDefaultsKw showrepr=true

struct SExtraCtor
    a
    b
end
SExtraCtor(a) = SExtraCtor(a, 2)
SExtraCtor() = SExtraCtor(1, 2)
@batteries SExtraCtor showrepr=true

Base.@kwdef struct SMissingDefault
    a = missing
    b = 1
end
@batteries SMissingDefault showrepr=true

struct SNaNCtor
    x::Float64
end
SNaNCtor() = SNaNCtor(NaN)
@batteries SNaNCtor showrepr=true

struct SHybrid
    a
    b
    c
end
SHybrid(a, b; c=3) = SHybrid(a, b, c)
@batteries SHybrid showrepr=true

@testset "showrepr shortest representation" begin
    # All defaults: empty constructor wins.
    @test sprint(show, SDefaults()) == "SDefaults()"
    # One non-default: only that field is shown.
    @test sprint(show, SDefaults(b=10)) == "SDefaults(b = 10)"
    # Last non-default with defaults preceding it.
    @test sprint(show, SDefaults(c=30)) == "SDefaults(c = 30)"
    # Multiple non-defaults: round-trip plus a sanity length bound. We do
    # not pin the exact rendering — the algorithm may pick the kwarg or
    # positional form depending on tie-breaking — but it must be no
    # longer than the naive all-positional form.
    s = sprint(show, SDefaults(a=10, c=30))
    @test SDefaults(a=10, c=30) == eval(Meta.parse(s))
    @test length(s) <= length("SDefaults(10, 2, 30)")
    # All non-default.
    s = sprint(show, SDefaults(a=10, b=20, c=30))
    @test SDefaults(a=10, b=20, c=30) == eval(Meta.parse(s))

    # `Base.@kwdef` synthesizes a kwconstructor that `showrepr` picks up
    # without `kwconstructor=true` being passed to `@batteries`.
    @test sprint(show, SDefaultsKw()) == "SDefaultsKw()"
    s = sprint(show, SDefaultsKw(b=10))
    @test SDefaultsKw(b=10) == eval(Meta.parse(s))
    @test length(s) <= length("SDefaultsKw(1, 10)")

    # When extra positional constructors exist, the shortest one wins
    # over the keyword form.
    @test sprint(show, SExtraCtor(1, 2)) == "SExtraCtor()"
    @test sprint(show, SExtraCtor(7, 2)) == "SExtraCtor(7)"
    @test sprint(show, SExtraCtor(7, 8)) == "SExtraCtor(7, 8)"

    # `missing` as a default value is handled correctly: a value of
    # `missing` matches the default (via `isequal`), while non-`missing`
    # values do not.
    @test sprint(show, SMissingDefault()) == "SMissingDefault()"
    @test sprint(show, SMissingDefault(a=missing, b=2)) == "SMissingDefault(b = 2)"
    s = sprint(show, SMissingDefault(a=42, b=1))
    @test SMissingDefault(a=42, b=1) == eval(Meta.parse(s)) ||
          isequal(SMissingDefault(a=42, b=1), eval(Meta.parse(s)))

    # `NaN` field values are recognized as recreated even though
    # `NaN == NaN` is `false`.
    @test sprint(show, SNaNCtor(NaN)) == "SNaNCtor()"

    # Hybrid constructor `SHybrid(a, b; c=3)`: when `c == 3`, the kwarg
    # is dropped and the 2-arg form wins. When `c` differs, the 3-arg
    # positional inner constructor happens to be shorter than the kwarg
    # form, so it wins. Either way the rendering recreates the object.
    @test sprint(show, SHybrid(1, 2, 3)) == "SHybrid(1, 2)"
    s = sprint(show, SHybrid(1, 2, 9))
    @test SHybrid(1, 2, 9) == eval(Meta.parse(s))
    @test length(s) <= length("SHybrid(1, 2, c = 9)")
end

# Unsigned fields render shorter as signed decimals when the constructor
# accepts the substitution (here: typed fields convert from `Int`).
struct SUnsigned
    a::UInt8
    b::UInt64
end
@batteries SUnsigned showrepr=true

@testset "showrepr unsigned shortening" begin
    @test sprint(show, SUnsigned(0x07, UInt64(42))) == "SUnsigned(7, 42)"
    s = sprint(show, SUnsigned(0xff, UInt64(99)))
    @test eval(Meta.parse(s)) == SUnsigned(0xff, UInt64(99))
end

# Whole-valued floats render as integer literals when the constructor
# accepts them; non-integer, non-finite, and `-0.0` values are left alone.
struct SFloatFields
    x::Float64
    y::Float64
end
@batteries SFloatFields showrepr=true

@testset "showrepr float shortening" begin
    @test sprint(show, SFloatFields(2.0, 3.0)) == "SFloatFields(2, 3)"
    @test sprint(show, SFloatFields(2.5, 3.0)) == "SFloatFields(2.5, 3)"
    @test sprint(show, SFloatFields(Inf, 1.0)) == "SFloatFields(Inf, 1)"
    # `NaN` is non-finite and must not be shortened to an integer.
    s = sprint(show, SFloatFields(NaN, 2.0))
    @test occursin("NaN", s)
    @test isequal(eval(Meta.parse(s)), SFloatFields(NaN, 2.0))
    # -0.0 must round-trip exactly under isequal (the user may rely on the sign bit).
    s = sprint(show, SFloatFields(-0.0, 1.0))
    @test occursin("-0.0", s)
    @test isequal(eval(Meta.parse(s)), SFloatFields(-0.0, 1.0))
end

# Rationals with denominator 1 render as bare integers when the constructor
# accepts them; non-unit denominators are left alone.
struct SRatFields
    a::Rational{Int}
    b::Rational{Int}
end
@batteries SRatFields showrepr=true

@testset "showrepr rational shortening" begin
    @test sprint(show, SRatFields(2//1, 3//4)) == "SRatFields(2, 3//4)"
    @test sprint(show, SRatFields(0//1, 5//1)) == "SRatFields(0, 5)"
    s = sprint(show, SRatFields(7//1, -2//3))
    @test eval(Meta.parse(s)) == SRatFields(7//1, -2//3)
end

# Complex numbers with zero imaginary part render as bare reals when the
# constructor accepts them; non-zero imaginary parts are left alone.
struct SCplxFields
    a::Complex{Int}
    b::Complex{Int}
end
@batteries SCplxFields showrepr=true

@testset "showrepr complex shortening" begin
    @test sprint(show, SCplxFields(2 + 0im, 3 + 4im)) == "SCplxFields(2, 3 + 4im)"
    @test sprint(show, SCplxFields(0 + 0im, 1 + 0im)) == "SCplxFields(0, 1)"
    s = sprint(show, SCplxFields(7 + 0im, -2 + 5im))
    @test eval(Meta.parse(s)) == SCplxFields(7 + 0im, -2 + 5im)
end

# `kwshow` and `showrepr` both target `Base.show` and are mutually exclusive.
struct SBothShow; a; end
@testset "showrepr/kwshow mutual exclusion" begin
    if VERSION >= v"1.8"
        @test_throws "mutually exclusive" @macroexpand @batteries SBothShow kwshow=true showrepr=true
    else
        @test_throws Exception @macroexpand @batteries SBothShow kwshow=true showrepr=true
    end
end

# When no constructor recreates the object, `showrepr` falls back to a
# named-tuple-style rendering. We trigger this with a struct whose only
# user-defined constructor unconditionally errors and which has a single
# typed field so that the auto-generated inner constructor also fails on
# the held value (we install one via `Core.setfield!` on a mutable proxy).
mutable struct SFallback
    a::Int
    SFallback() = error("rejected")
end
let s = ccall(:jl_new_struct_uninit, Any, (Any,), SFallback)::SFallback
    s.a = 7
    global _sfallback_inst = s
end
@batteries SFallback showrepr=true selfconstructor=false eq=false isequal=false hash=false

@testset "showrepr fallback when no constructor recreates" begin
    s = sprint(show, _sfallback_inst)
    @test occursin("SFallback", s)
    @test occursin("a", s) && occursin("7", s)
end

# Vararg constructors must be skipped (we don't know how many fields to splat).
struct SVararg
    a
    b
end
SVararg(args...) = SVararg(args[1], args[2])
@batteries SVararg showrepr=true

@testset "showrepr skips vararg constructors" begin
    s = sprint(show, SVararg(1, 2))
    @test SVararg(1, 2) == eval(Meta.parse(s))
end

@enum EnumNoBatteries UsesGas UsesPlug UsesMuscles

@enum Color Red Blue Green
@enumbatteries Color string_conversion = true symbol_conversion = true selfconstructor = false

@enum Shape Circle = 7 Square = 8
@enumbatteries Shape symbol_conversion = true typesalt = 0x0578044908fb9846

@enum Size Small Medium Large
@enumbatteries Size hash = true

@testset "@enumbatteries" begin
    @test SH.has_batteries(Color)
    @test !SH.has_batteries(EnumNoBatteries)
    @test Red === @inferred Color("Red")
    @test Red === @inferred convert(Color, "Red")
    @test "Red" === @inferred String(Red)
    @test "Red" === @inferred convert(String, Red)
    @test_throws ArgumentError Color("Nonsense")
    @test_throws MethodError Color(Red)

    @test :Red === @inferred Symbol(Red)
    @test :Red === @inferred convert(Symbol, Red)
    @test Red === @inferred Color(:Red)
    @test Red === @inferred convert(Color, :Red)
    @test_throws ArgumentError Color(:Nonsense)
    res = @test_throws ArgumentError convert(Color, :nonsense)
    @test occursin(":nonsense", res.value.msg)
    @test occursin(":Red", res.value.msg)
    @test occursin(":Blue", res.value.msg)
    @test occursin(":Green", res.value.msg)

    @test :Circle === @inferred Symbol(Circle)
    @test :Circle === @inferred convert(Symbol, Circle)
    @test Circle === @inferred Shape(:Circle)
    @test Circle === @inferred convert(Shape, :Circle)
    @test Circle === @inferred Shape(Circle)
    @test_throws ArgumentError Shape(:Nonsense)
    res = @test_throws ArgumentError convert(Shape, :nonsense)
    @test occursin(":Circle", res.value.msg)
    @test occursin(":Square", res.value.msg)

    @test_throws Exception String(Circle)
    @test_throws Exception convert(String, Circle)
    @test_throws Exception Shape("Circle")
    @test_throws Exception convert(Shape, "Circle")
end

@enum Negative MinusOne=-1 MinusTwo=-2 MinusThree=-3
@enumbatteries Negative typesalt = 0xd11b6121f2b8cd22

@testset "@enumbatteries hash" begin
    # hash with typesalt
    @test hash(Circle) == hash(7, hash(0x0578044908fb9846))
    @test hash(Square) == hash(8, hash(0x0578044908fb9846))

    # hash = true
    @test hash(Small) == hash(0, hash(Size))
    @test hash(Medium) == hash(1, hash(Size))
    @test hash(Large) == hash(2, hash(Size))

    # no hash by default
    @test hash(Red) != hash(0, hash(Color))

    h = 0xed315b93bf264f3e
    typesalt = 0xd11b6121f2b8cd22
    @test hash(MinusOne, h) == hash(-1, hash(typesalt, h))
    @test hash(MinusTwo, h) == hash(-2, hash(typesalt, h))
end

# `@enumbattery T ...`: opt-in variant of `@enumbatteries`.
@enum ECol1 ECol1A ECol1B
@enumbattery ECol1 symbol_conversion

@enum ECol2 ECol2A=4 ECol2B=5
@enumbattery ECol2 hash typesalt=0xfedcba9876543210

@enum ECol3 ECol3A ECol3B
@enumbattery ECol3  # legal: only the always-on enum_from_*/from_enum methods + has_batteries

@testset "@enumbattery" begin
    # symbol_conversion enabled, string_conversion not.
    @test ECol1(:ECol1A) === ECol1A
    @test Symbol(ECol1A) === :ECol1A
    @test_throws Exception ECol1("ECol1A")          # string_conversion off
    # selfconstructor off too: ECol1(::ECol1) is not defined.
    @test_throws Exception ECol1(ECol1A)

    # hash + typesalt works without auto-enabling anything else.
    h = 0x55aa55aa55aa55aa
    @test hash(ECol2A, h) == hash(4, hash(0xfedcba9876543210, h))

    # Empty `@enumbattery` is legal; the always-on methods are there.
    @test StructHelpers.has_batteries(ECol3)
    @test StructHelpers.string_from_enum(ECol3A) == "ECol3A"
end

struct Bad end
@testset "Error messages" begin
    @macroexpand @batteries Bad
    @macroexpand @batteries Bad typesalt = 0xb6a4b9eeeb03b58b
    if VERSION >= v"1.7"
        @test_throws "`typesalt` must be literally `nothing` or an unsigned integer." @macroexpand @batteries Bad typesalt = "ouch"
        @test_throws "Unsupported keyword." @macroexpand @batteries Bad does_not_exist = true
        @test_throws "Bad keyword argument value" @macroexpand @batteries Bad hash=:nonsense
        @test_throws "Bad keyword argument value" @macroexpand @batteries Bad StructTypes=:nonsense
    end
end

abstract type AbstractHashEqAs end
function SH.hash_eq_as(x::AbstractHashEqAs)
    return x.hash_eq_as(x.payload)
end

struct HashEqAs <: AbstractHashEqAs
    hash_eq_as
    payload
end
SH.@batteries HashEqAs
struct HashEqAsTS1 <: AbstractHashEqAs
    hash_eq_as
    payload
end
SH.@batteries HashEqAsTS1 typesalt = 1

struct HashEqAsTS1b <: AbstractHashEqAs
    hash_eq_as
    payload
end
SH.@batteries HashEqAsTS1b typesalt = 1

struct HashEqAsTS2 <: AbstractHashEqAs
    hash_eq_as
    payload
end
SH.@batteries HashEqAsTS2 typesalt = 2

@testset "hash_eq_as" begin
    @test HashEqAs(identity, 1) != HashEqAs(identity, -1)
    @test HashEqAs(abs, 1) == HashEqAs(abs, -1)
    @test isequal(HashEqAs(identity, 1), HashEqAs(x->x, 1))

    @test hash(HashEqAs(identity, 1)) != hash(HashEqAs(identity, -1))
    @test hash(HashEqAs(abs, 1)) === hash(HashEqAs(abs, -1))
    @test hash(HashEqAs(identity, 1)) === hash(HashEqAs(x->x, 1))

    @test hash(HashEqAsTS1(identity, 1)) != hash(HashEqAsTS1(identity, -1))
    @test hash(HashEqAsTS1(abs, 1)) == hash(HashEqAsTS1(abs, -1))
    @test hash(HashEqAsTS1b(abs, 1)) == hash(HashEqAsTS1(abs, -1))
    @test hash(HashEqAsTS2(abs, 1)) != hash(HashEqAsTS1(abs, -1))

    @test hash(HashEqAsTS1(x->2x::Int, 1)) === hash(HashEqAsTS1(identity, 2))
    @test hash(HashEqAsTS2(x->2x::Int, 1)) != hash(HashEqAsTS1(identity, 2))
    # The contract for `typesalt = N` is
    #   hash(o, h) == hash(hash_eq_as(o), hash(N, h))
    # which (by design) excludes the type identity itself. We check
    # this contract directly; pinning literal hash values would be
    # fragile because `hash(::Int, ::UInt)` is not stable across Julia
    # versions. We pass an explicit seed `h` so the check does not
    # depend on `hash(x)`'s no-arg default (which changed in Julia
    # 1.11+ to use a randomized initial seed).
    let h = UInt(0)
        @test hash(HashEqAsTS1(identity, 1), h) === hash(1, hash(1, h))
        @test hash(HashEqAsTS2(x->5x, 1), h)    === hash(5, hash(2, h))
    end
end

mutable struct HashEqErr
    a
    b
end
Base.hash(::HashEqErr, h::UInt) = error()
Base.isequal(::HashEqErr, ::HashEqErr) = error()
Base.:(==)(::HashEqErr, ::HashEqErr) = error()

@testset "structural hash eq" begin
    S = HashEqErr
    @test SH.structural_eq(S(1,3), S(1,3))
    @test !SH.structural_eq(S(1,NaN), S(1,NaN))
    @test SH.structural_isequal(S(1,NaN), S(1,NaN))
    @test !SH.structural_isequal(S(2,NaN), S(1,NaN))
    @test SH.structural_hash(S(2,NaN), UInt(0)) != SH.structural_hash(S(1,NaN), UInt(0))
    @test SH.structural_hash(S(2,NaN), UInt(0)) == SH.structural_hash(S(2,NaN), UInt(0))
    @test SH.structural_hash(S(2,NaN), UInt(0)) != SH.structural_hash(S(2,NaN), UInt(1))
end

struct WithStructTypes
    x
    y
end
SH.@batteries WithStructTypes StructTypes=true

import StructTypes as ST
@testset "StructTypes" begin
    with = WithStructTypes(1,2)
    @test ST.StructType(typeof(with)) == ST.Struct()
end
