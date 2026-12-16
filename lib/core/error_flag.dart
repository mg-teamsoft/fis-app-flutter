enum ErrorType {
  error('❌', 'Error'),
  warning('⚠️', 'Warning'),
  info('ℹ️', 'Info');

  const ErrorType(this.icon, this.text);
  final String icon;
  final String text;
}

class ErrorFlag {
  ErrorFlag({
    required this._type,
    required this._code,
    required this._errorName,
    required this._message,
    required this._details,
  });

  final ErrorType _type;
  final int _code;
  final String _errorName;
  final String _message;
  final String _details;

  String get showError =>
      '${_type.icon} ${_type.text} | $_code | $_errorName : $_message ';
  String get showErrorDebug =>
      '${_type.icon} ${_type.text} | Error Code: $_code | Error Name: $_errorName | Message: $_message | Details: $_details';
  String get errorCode => '${_type.text}_${_code}_${_errorName}_$_details';
}
