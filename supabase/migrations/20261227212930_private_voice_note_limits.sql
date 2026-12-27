-- Bound inline private voice-note payload size and duration.
alter table public.chat_direct_messages
  drop constraint if exists chat_direct_messages_audio_payload_check;
alter table public.chat_direct_messages
  add constraint chat_direct_messages_audio_payload_check
  check (
    message_type <> 'audio'
    or (
      media_url is not null
      and length(media_url) <= 750000
      and duration_seconds between 1 and 60
    )
  );
