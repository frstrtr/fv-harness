/-!
# A counter with a cap (the spec-methods control model)
`bump n cap` counts one up while below the cap, and stays at the cap.
-/
namespace SM

def bump (n cap : Nat) : Nat := if n < cap then n + 1 else n

end SM
