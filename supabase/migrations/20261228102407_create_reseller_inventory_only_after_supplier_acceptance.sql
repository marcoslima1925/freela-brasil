-- Freela Comércio
-- A solicitação do pedido não deve criar itens em Minha Revenda.
-- O inventário do revendedor é criado exclusivamente após o aceite do fornecedor
-- pela função private.respond_to_order_request.

CREATE OR REPLACE FUNCTION private.place_order_request(p_items jsonb, p_delivery jsonb DEFAULT '{}'::jsonb)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
declare
  v_user uuid := auth.uid();
  v_item record;
  v_product public.products%rowtype;
  v_total numeric(12,2) := 0;
  v_order_id uuid;
  v_name text;
  v_phone text;
  v_address text;
  v_method text;
  v_seller_id uuid;
begin
  if v_user is null then raise exception 'Entre na sua conta para solicitar um pedido.'; end if;

  if not exists (
    select 1 from public.user_roles ur
    where ur.user_id = v_user and ur.role = 'buyer' and ur.status = 'active'
  ) and not exists (
    select 1 from public.user_roles ur
    where ur.user_id = v_user and ur.role = 'reseller' and ur.status = 'active'
  ) then
    raise exception 'Sua conta precisa ter perfil Comprador ou Revendedor ativo.';
  end if;

  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) < 1 or jsonb_array_length(p_items) > 30 then
    raise exception 'O pedido deve conter entre 1 e 30 itens.';
  end if;
  if p_delivery is null or jsonb_typeof(p_delivery) <> 'object' then
    raise exception 'Os dados de recebimento são inválidos.';
  end if;

  v_name := trim(coalesce(p_delivery->>'name',''));
  v_phone := trim(coalesce(p_delivery->>'phone',''));
  v_address := trim(coalesce(p_delivery->>'address',''));
  v_method := trim(coalesce(p_delivery->>'method','Entrega'));

  if v_name = '' or v_phone = '' then
    raise exception 'Informe nome e telefone para o fornecedor entrar em contato.';
  end if;
  if v_method not in ('Entrega','Retirada') then raise exception 'Modalidade de recebimento inválida.'; end if;
  if v_method = 'Entrega' and v_address = '' then raise exception 'Informe o endereço para entrega.'; end if;

  for v_item in
    select x.product_id, sum(x.quantity)::integer as quantity
    from jsonb_to_recordset(p_items) as x(product_id uuid, quantity integer)
    group by x.product_id
  loop
    if v_item.product_id is null or v_item.quantity is null or v_item.quantity < 1 or v_item.quantity > 300 then
      raise exception 'Produto ou quantidade inválida.';
    end if;
    select * into v_product from public.products
    where id = v_item.product_id and status = 'active'
    for update;
    if not found then raise exception 'Um dos produtos não está mais disponível.'; end if;
    if v_product.owner_id = v_user then raise exception 'Você não pode solicitar seu próprio produto.'; end if;
    if not private.is_active_supplier(v_product.owner_id) then
      raise exception 'Um dos fornecedores não está habilitado para vender.';
    end if;
    if v_product.stock_quantity < v_item.quantity then
      raise exception 'Estoque insuficiente para o produto: %', v_product.name;
    end if;
    if v_seller_id is null then v_seller_id := v_product.owner_id;
    elsif v_seller_id <> v_product.owner_id then
      raise exception 'Faça um pedido por fornecedor para que cada loja confirme seus próprios itens.';
    end if;
    v_total := v_total + (v_product.price * v_item.quantity);
  end loop;

  insert into public.orders(buyer_id,status,payment_status,total_amount,delivery_details)
  values(v_user,'pending_supplier_confirmation','not_started',v_total,
    jsonb_build_object('name',v_name,'phone',v_phone,'address',v_address,'method',v_method))
  returning id into v_order_id;

  for v_item in
    select x.product_id, sum(x.quantity)::integer as quantity
    from jsonb_to_recordset(p_items) as x(product_id uuid, quantity integer)
    group by x.product_id
  loop
    select * into v_product from public.products where id = v_item.product_id;
    insert into public.order_items(order_id,product_id,seller_id,product_name,unit_price,quantity,line_total)
    values(v_order_id,v_product.id,v_product.owner_id,v_product.name,v_product.price,v_item.quantity,v_product.price*v_item.quantity);
  end loop;

  return v_order_id;
end;
$function$;
