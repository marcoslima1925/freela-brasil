-- Limit reseller inventory edits to the retail price.
-- State transitions are handled by authenticated, ownership-checking RPC functions.

GRANT UPDATE (retail_price) ON TABLE public.reseller_inventory TO authenticated;

CREATE OR REPLACE FUNCTION public.confirm_reseller_inventory_received(p_inventory_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_user uuid := auth.uid();
  v_updated integer;
BEGIN
  IF v_user IS NULL THEN RAISE EXCEPTION 'Entre na sua conta.'; END IF;
  UPDATE public.reseller_inventory
  SET status = 'available', updated_at = now()
  WHERE id = p_inventory_id
    AND reseller_id = v_user
    AND status = 'awaiting_delivery'
    AND retail_price IS NOT NULL
    AND retail_price >= cost_price;
  GET DIAGNOSTICS v_updated = ROW_COUNT;
  IF v_updated <> 1 THEN
    RAISE EXCEPTION 'Defina um preço de venda igual ou maior que o custo antes de confirmar o recebimento.';
  END IF;
  RETURN 'available';
END;
$function$;

CREATE OR REPLACE FUNCTION public.archive_reseller_inventory(p_inventory_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_user uuid := auth.uid();
  v_updated integer;
BEGIN
  IF v_user IS NULL THEN RAISE EXCEPTION 'Entre na sua conta.'; END IF;
  UPDATE public.reseller_inventory
  SET status = 'archived', updated_at = now()
  WHERE id = p_inventory_id
    AND reseller_id = v_user
    AND status = 'available';
  GET DIAGNOSTICS v_updated = ROW_COUNT;
  IF v_updated <> 1 THEN
    RAISE EXCEPTION 'Somente produtos disponíveis na sua revenda podem ser arquivados.';
  END IF;
  RETURN 'archived';
END;
$function$;

REVOKE ALL ON FUNCTION public.confirm_reseller_inventory_received(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.archive_reseller_inventory(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.confirm_reseller_inventory_received(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.archive_reseller_inventory(uuid) TO authenticated;
