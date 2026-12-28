-- State changes must go through the validated receipt/archive RPC functions.
REVOKE UPDATE (status) ON TABLE public.reseller_inventory FROM authenticated;
