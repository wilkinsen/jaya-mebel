-- JAYA MEBEL: migrasi online warehouse, RFID, stock opname, dan pengiriman
-- Jalankan sekali di Supabase SQL Editor pada project Production yang sudah digunakan.
-- Tidak menghapus data/tabel yang sudah ada.

-- Paket unit harus punya UUID permanen di Supabase.
create index if not exists jm_packages_po_item_idx
  on public.jm_packages(purchase_order_item_id, package_sequence);

alter table public.jm_packages
  add column if not exists order_id uuid references public.orders(id),
  add column if not exists shipped_at timestamptz,
  add column if not exists delivered_at timestamptz;

create or replace function public.jm_sync_all_po_packages()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count integer := 0;
  r record;
  n integer;
begin
  if auth.uid() is null or not public.is_staff_or_admin() then
    raise exception 'Akses ditolak: hanya staff/admin.';
  end if;

  for r in
    select poi.id, poi.product_id, poi.quantity
    from public.purchase_order_items poi
    join public.purchase_orders po on po.id = poi.purchase_order_id
    where po.status not in ('Dibatalkan', 'CANCELLED', 'CANCELED')
  loop
    for n in 1..greatest(coalesce(r.quantity, 0), 0) loop
      if not exists (
        select 1 from public.jm_packages p
        where p.purchase_order_item_id = r.id and p.package_sequence = n
      ) then
        insert into public.jm_packages(product_id, purchase_order_item_id, package_sequence, status, condition_status)
        values (r.product_id, r.id, n, 'REGISTERED', 'BELUM_DIPERIKSA');
        v_count := v_count + 1;
      end if;
    end loop;
  end loop;
  return v_count;
end;
$$;

create or replace function public.jm_save_stock_opname(
  p_product_id uuid,
  p_physical_stock integer,
  p_note text,
  p_package_ids uuid[] default '{}'::uuid[]
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_before integer;
  v_diff integer;
  v_id uuid;
  v_name text;
  v_count integer;
begin
  if auth.uid() is null or not public.is_staff_or_admin() then
    raise exception 'Akses ditolak: hanya staff/admin.';
  end if;
  if p_physical_stock is null or p_physical_stock < 0 then
    raise exception 'Jumlah stok fisik tidak valid.';
  end if;
  if nullif(trim(coalesce(p_note, '')), '') is null then
    raise exception 'Catatan/alasan stock opname wajib diisi.';
  end if;

  select stock, name into v_before, v_name
  from public.products where id = p_product_id for update;
  if not found then raise exception 'Produk tidak ditemukan.'; end if;

  if coalesce(array_length(p_package_ids, 1), 0) > 0 then
    select count(*) into v_count from public.jm_packages
    where id = any(p_package_ids) and product_id = p_product_id and status = 'IN_STOCK';
    if v_count <> array_length(p_package_ids, 1) then
      raise exception 'Daftar RFID tidak valid, duplikat, atau paket bukan IN_STOCK.';
    end if;
    if p_physical_stock <> v_count then
      raise exception 'Jumlah fisik harus sama dengan jumlah RFID unik yang discan.';
    end if;
  end if;

  v_diff := p_physical_stock - coalesce(v_before, 0);
  insert into public.stock_opnames(product_id, system_stock, physical_stock, difference, note, created_by)
  values (p_product_id, coalesce(v_before, 0), p_physical_stock, v_diff, p_note, auth.uid())
  returning id into v_id;

  update public.products set stock = p_physical_stock, updated_at = now() where id = p_product_id;
  if v_diff <> 0 then
    insert into public.stock_movements(product_id, movement_type, quantity, reference_type, reference_id, note, created_by)
    values (p_product_id, 'Penyesuaian stock opname', v_diff, 'stock_opname', v_id, p_note, auth.uid());
  end if;
  return v_id;
end;
$$;

create or replace function public.jm_ship_order_with_packages(
  p_order_id text,
  p_package_ids uuid[],
  p_courier text,
  p_vehicle text default null,
  p_tracking_number text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order_id uuid;
  v_count integer;
  v_expected integer;
  v_package_count integer;
begin
  if auth.uid() is null or not public.is_staff_or_admin() then
    raise exception 'Akses ditolak: hanya staff/admin.';
  end if;
  v_order_id := p_order_id::uuid;
  if coalesce(array_length(p_package_ids, 1), 0) = 0 then
    raise exception 'Paket pengiriman belum dipilih.';
  end if;
  if nullif(trim(coalesce(p_courier, '')), '') is null then
    raise exception 'Nama kurir wajib diisi.';
  end if;
  select coalesce(sum(quantity), 0)::integer into v_expected
  from public.order_items where order_id = v_order_id;
  if v_expected <> array_length(p_package_ids, 1) then
    raise exception 'Jumlah paket RFID tidak sama dengan jumlah unit pesanan.';
  end if;
  select count(*) into v_count from public.jm_packages
  where id = any(p_package_ids) and status = 'IN_STOCK';
  if v_count <> array_length(p_package_ids, 1) then
    raise exception 'Ada paket yang tidak lagi berstatus IN_STOCK atau daftar RFID duplikat.';
  end if;
  select count(*) into v_package_count
  from (
    select oi.product_id, oi.quantity, count(p.id) as package_qty
    from public.order_items oi
    left join public.jm_packages p on p.id = any(p_package_ids) and p.product_id = oi.product_id
    where oi.order_id = v_order_id
    group by oi.product_id, oi.quantity
  ) x where x.package_qty <> x.quantity;
  if v_package_count > 0 then raise exception 'RFID yang discan tidak sesuai produk dalam pesanan.'; end if;

  -- Stok produk TIDAK dikurangi lagi: jm_checkout sudah mengurangi stok saat order dibuat.
  perform public.jm_set_order_status(p_order_id, 'ship', p_courier, p_vehicle, p_tracking_number);
  update public.jm_packages
  set status = 'OUT_FOR_DELIVERY', order_id = v_order_id, shipped_at = now(), location_code = 'Dalam pengiriman', updated_at = now()
  where id = any(p_package_ids);

  insert into public.jm_rfid_scan_events(epc_code, package_id, event_type, scanned_by, metadata)
  select coalesce(p.package_code, t.epc_code), p.id, 'ORDER_SHIPMENT', auth.uid(), jsonb_build_object('order_id', v_order_id)
  from public.jm_packages p
  left join public.jm_package_rfid_tags t on t.package_id = p.id and t.is_active = true
  where p.id = any(p_package_ids);
end;
$$;

create or replace function public.jm_complete_order_with_packages(p_order_id text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare v_order_id uuid;
begin
  if auth.uid() is null or not public.is_staff_or_admin() then
    raise exception 'Akses ditolak: hanya staff/admin.';
  end if;
  v_order_id := p_order_id::uuid;
  perform public.jm_set_order_status(p_order_id, 'done', null, null, null);
  update public.jm_packages set status = 'DELIVERED', delivered_at = now(), location_code = 'Diterima customer', updated_at = now()
  where order_id = v_order_id and status = 'OUT_FOR_DELIVERY';
end;
$$;

revoke all on function public.jm_sync_all_po_packages() from public, anon;
revoke all on function public.jm_save_stock_opname(uuid, integer, text, uuid[]) from public, anon;
revoke all on function public.jm_ship_order_with_packages(text, uuid[], text, text, text) from public, anon;
revoke all on function public.jm_complete_order_with_packages(text) from public, anon;
grant execute on function public.jm_sync_all_po_packages() to authenticated;
grant execute on function public.jm_save_stock_opname(uuid, integer, text, uuid[]) to authenticated;
grant execute on function public.jm_ship_order_with_packages(text, uuid[], text, text, text) to authenticated;
grant execute on function public.jm_complete_order_with_packages(text) to authenticated;

create or replace function public.jm_start_delivery(p_delivery_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare v_total integer; v_loaded integer;
begin
  if auth.uid() is null or not public.is_staff_or_admin() then raise exception 'Akses ditolak: hanya staff/admin.'; end if;
  perform 1 from public.jm_deliveries where id = p_delivery_id for update;
  if not found then raise exception 'Delivery tidak ditemukan.'; end if;
  perform 1 from public.jm_delivery_packages where delivery_id = p_delivery_id for update;
  select count(*), count(*) filter (where delivery_status = 'LOADED') into v_total, v_loaded
  from public.jm_delivery_packages where delivery_id = p_delivery_id;
  if v_total = 0 or v_loaded <> v_total then raise exception 'Semua paket harus lolos verifikasi loading terlebih dahulu.'; end if;
  update public.jm_deliveries set status = 'IN_TRANSIT', departed_at = now(), updated_at = now() where id = p_delivery_id and status in ('DRAFT','READY_FOR_LOADING');
  if not found then raise exception 'Delivery tidak ditemukan atau statusnya tidak dapat dimulai.'; end if;
  update public.jm_delivery_packages set delivery_status = 'IN_TRANSIT' where delivery_id = p_delivery_id;
  update public.jm_packages p set status = 'IN_TRANSIT', updated_at = now()
  from public.jm_delivery_packages dp where dp.delivery_id = p_delivery_id and dp.package_id = p.id;
end;
$$;

create or replace function public.jm_complete_delivery(p_delivery_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare v_total integer; v_transit integer;
begin
  if auth.uid() is null or not public.is_staff_or_admin() then raise exception 'Akses ditolak: hanya staff/admin.'; end if;
  perform 1 from public.jm_deliveries where id = p_delivery_id for update;
  if not found then raise exception 'Delivery tidak ditemukan.'; end if;
  perform 1 from public.jm_delivery_packages where delivery_id = p_delivery_id for update;
  select count(*), count(*) filter (where delivery_status = 'IN_TRANSIT') into v_total, v_transit
  from public.jm_delivery_packages where delivery_id = p_delivery_id;
  if v_total = 0 or v_transit <> v_total then raise exception 'Semua paket harus berstatus IN_TRANSIT sebelum pengiriman diselesaikan.'; end if;
  update public.jm_deliveries set status = 'COMPLETED', completed_at = now(), updated_at = now() where id = p_delivery_id and status = 'IN_TRANSIT';
  if not found then raise exception 'Delivery tidak ditemukan atau belum berjalan.'; end if;
  update public.jm_delivery_packages set delivery_status = 'DELIVERED', delivered_at = now() where delivery_id = p_delivery_id;
  update public.jm_packages p set status = 'DELIVERED', delivered_at = now(), location_code = 'Diterima tujuan', updated_at = now()
  from public.jm_delivery_packages dp where dp.delivery_id = p_delivery_id and dp.package_id = p.id;
end;
$$;

revoke all on function public.jm_start_delivery(uuid) from public, anon;
revoke all on function public.jm_complete_delivery(uuid) from public, anon;
grant execute on function public.jm_start_delivery(uuid) to authenticated;
grant execute on function public.jm_complete_delivery(uuid) to authenticated;
