-- JAYA MEBEL: perbaikan ulasan dan pengajuan pembatalan/refund customer
-- Jalankan sekali di Supabase SQL Editor setelah migration warehouse sebelumnya.
-- Tidak menghapus data.

-- Kolom status refund diperlukan oleh halaman pesanan/admin.
alter table public.orders
  add column if not exists refund_status text,
  add column if not exists refund_info text;

create or replace function public.jm_customer_cancel_order(
  p_order_id text,
  p_reason text,
  p_refund_info text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.orders%rowtype;
  v_item record;
  v_refund_method text;
begin
  if auth.uid() is null then
    raise exception 'Silakan login terlebih dahulu.';
  end if;

  if nullif(trim(coalesce(p_reason, '')), '') is null then
    raise exception 'Alasan pembatalan wajib diisi.';
  end if;

  select *
    into v_order
  from public.orders
  where id::text = p_order_id
    and user_id = auth.uid()
  for update;

  if not found then
    raise exception 'Pesanan tidak ditemukan atau bukan milik akun Anda.';
  end if;

  -- Hanya pesanan yang belum dikonfirmasi/diproses/dikirim yang dapat dibatalkan sendiri.
  if lower(coalesce(v_order.order_status, '')) not in
     ('menunggu konfirmasi', 'pending', 'menunggu konfirmasi pembayaran') then
    raise exception 'Pesanan sudah dikonfirmasi atau diproses. Hubungi admin untuk bantuan.';
  end if;

  if lower(coalesce(v_order.order_status, '')) in
     ('pesanan dikirim', 'dalam pengiriman', 'pesanan selesai', 'delivered', 'completed') then
    raise exception 'Pesanan yang sudah dikirim tidak dapat dibatalkan.';
  end if;

  if upper(coalesce(v_order.payment_method, 'COD')) <> 'COD'
     and nullif(trim(coalesce(p_refund_info, '')), '') is null then
    raise exception 'Tujuan pengembalian dana wajib diisi.';
  end if;

  -- Kembalikan stok hanya bila stok memang dipotong saat checkout dan belum pernah dikembalikan.
  if coalesce(v_order.stock_deducted, false)
     and not coalesce(v_order.stock_returned, false) then
    for v_item in
      select product_id, quantity, product_name
      from public.order_items
      where order_id = v_order.id
    loop
      update public.products
      set stock = coalesce(stock, 0) + coalesce(v_item.quantity, 0),
          updated_at = now()
      where id = v_item.product_id;

      insert into public.stock_movements
        (product_id, movement_type, quantity, reference_type, reference_id, note, created_by)
      values
        (v_item.product_id, 'Masuk', coalesce(v_item.quantity, 0),
         'order_cancel', v_order.id,
         'Pengembalian stok dari pembatalan pesanan ' || coalesce(v_order.order_number, v_order.id::text),
         auth.uid());
    end loop;
  end if;

  update public.orders
  set order_status = 'Pesanan Dibatalkan',
      cancelled_reason = trim(p_reason),
      stock_returned = case
        when coalesce(stock_deducted, false) then true
        else coalesce(stock_returned, false)
      end,
      refund_info = nullif(trim(coalesce(p_refund_info, '')), ''),
      refund_status = case
        when upper(coalesce(payment_method, 'COD')) <> 'COD'
          then case
            when payment_status = 'Terverifikasi' then 'Diajukan'
            when payment_status = 'Menunggu Verifikasi' then 'Menunggu Verifikasi Pembayaran'
            else 'Perlu Pemeriksaan Admin'
          end
        else null
      end,
      updated_at = now()
  where id = v_order.id;

  -- Bila pembayaran sudah diverifikasi, buat permintaan refund resmi.
  -- Untuk pembayaran yang masih menunggu verifikasi, statusnya tetap menunggu admin.
  if upper(coalesce(v_order.payment_method, 'COD')) <> 'COD'
     and v_order.payment_status = 'Terverifikasi' then
    v_refund_method := coalesce(nullif(trim(v_order.payment_method), ''), 'Transfer');
    perform public.jm_submit_refund(
      v_order.id,
      coalesce(v_order.total, 0)::numeric,
      trim(p_reason),
      v_refund_method,
      trim(p_refund_info),
      null::uuid
    );
  end if;

  insert into public.activity_logs(activity, user_id, detail)
  values (
    'Customer membatalkan pesanan',
    auth.uid(),
    jsonb_build_object('order_id', v_order.id, 'reason', trim(p_reason))
  );
end;
$$;

revoke all on function public.jm_customer_cancel_order(text, text, text) from public, anon;
grant execute on function public.jm_customer_cancel_order(text, text, text) to authenticated;
