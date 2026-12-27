-- app_errors: ekran hatası kaydı. Herkes (giriş yapmış) ekler; yalnızca Yönetici ve Manager okur.
select tests.reset();
select tests.as_user(tests.uid('staff'));
select tests.check('personel hata kaydı ekler', tests.affected($$insert into app_errors (page, message, stack) values ('#mine', 'x', '')$$), 1);
select tests.denied('başkasının kimliğiyle ekleme olmaz', format($$insert into app_errors (message, user_id) values ('x', %L)$$, tests.uid('admin')));
select tests.fails('501 karakterlik ileti geçersiz', format($$insert into app_errors (message) values (%L)$$, repeat('a', 501)), '23514');
select tests.check('personel okuyamaz', (select count(*) from app_errors), 0);
select tests.denied('personel silemez', $$delete from app_errors$$);
select tests.as_user(tests.uid('supervisor'));
select tests.check('süpervizör okuyamaz', (select count(*) from app_errors), 0);
select tests.as_user(tests.uid('manager'));
select tests.check('manager okur', (select count(*) from app_errors), 1);
select tests.reset();
select tests.as_anon();
select tests.denied('girişsiz ekleyemez', $$insert into app_errors (message) values ('x')$$);
select tests.reset();
